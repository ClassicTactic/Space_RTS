--!strict
-- Keeps every server of a galaxy on the same map. Each galaxy has:
--   * a MemoryStore hash map holding the live state: planets ("p<id>"), fleets ("f<id>"),
--     moons ("m<id>"), players ("u<userId>": who holds their profile, name, shield, guild,
--     resources and fleets as they fight) and battle results on their way ("r<key>");
--   * a MessagingService topic carrying what changed, batched every half second, so other
--     servers apply it right away without reading the map;
--   * a lock map so two servers never fight the same fleets at once.
-- One server is the leader (a "leader" key refreshed every 20 s): it saves the backup
-- snapshot and respawns raiders and moons. Every MemoryStore and messaging call is wrapped
-- in pcall; when they fail (Studio without API access) the server plays the galaxy alone.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))

local Galaxy = require(script.Parent.Galaxy)
local GalaxyStore = require(script.Parent.GalaxyStore)
local PlayerData = require(script.Parent.PlayerData)
local PvE = require(script.Parent.PvE)
local Combat = require(script.Parent.Combat)

local GalaxyShare = {}

GalaxyShare.order = 3 -- after GalaxyStore, before PvE queues its raider spawn
GalaxyShare.FLUSH = 0.5
GalaxyShare.ITEM_TTL = 3 * 24 * 3600 -- planets and fleets (refreshed whenever they change)
GalaxyShare.USER_TTL = 120 -- a player entry not refreshed for this long is stale
GalaxyShare.USER_EVERY = 45
GalaxyShare.LEADER_EVERY = 20
GalaxyShare.LEADER_TTL = 60
GalaxyShare.LOCK_TTL = 15
GalaxyShare.MAX_MESSAGE = 900 -- bytes; MessagingService takes up to 1 kB

local map: MemoryStoreHashMap? = nil
local locks: MemoryStoreHashMap? = nil
local topic = ""
local online = false -- MemoryStores reachable
local leader = true
local myJob = if game.JobId ~= "" then game.JobId else "studio"

local pending: { [string]: any } = {} -- key -> value (false = removed), sent on the next flush
local userCache: { [number]: { at: number, v: any } } = {}
local dirtyUsers: { [number]: boolean } = {}

local function now(): number
	return Galaxy.now()
end

local function safe(fn: () -> any): (boolean, any)
	local ok, r = pcall(fn)
	if not ok then
		warn(`[GalaxyShare] {r}`)
	end
	return ok, r
end

function GalaxyShare.isLeader(): boolean
	return leader
end

-- What changed, as the value other servers apply.

local function planetValue(id: number): any
	local s = Galaxy.planets[id]
	return {
		o = s.owner,
		n = s.ownerName,
		g = s.guild,
		hp = s.hp,
		ha = s.hpAt,
		h = s.harass,
		hta = s.harassAt,
		l = s.lastHitAt,
		r = s.raiders,
	}
end

local function applyPlanet(id: number, v: any)
	Galaxy.applyRemotePlanet(id, {
		owner = v.o,
		ownerName = v.n,
		guild = v.g,
		hp = v.hp,
		hpAt = v.ha,
		harass = v.h,
		harassAt = v.hta,
		lastHitAt = v.l,
		raiders = v.r,
	})
end

local function apply(key: string, v: any)
	local kind, rest = string.sub(key, 1, 1), string.sub(key, 2)
	if kind == "p" then
		local id = tonumber(rest)
		if id and v then
			applyPlanet(id, v)
		end
	elseif kind == "f" then
		local f = Galaxy.fleets[rest]
		if f and not f.remote and f.kind == "player" and PlayerData.get(f.owner) then
			return -- our own fleet; this server is the one moving it
		end
		Galaxy.applyRemoteFleet(rest, if v then v else nil)
	elseif kind == "m" then
		local id = tonumber(rest)
		if id then
			if v and v.hp then
				Galaxy.applyRemoteMoon(id, v.hp)
			else
				Galaxy.applyRemoteMoon(id, nil, if v then v.gone else nil)
			end
		end
	elseif kind == "u" then
		local id = tonumber(rest)
		if id then
			userCache[id] = { at = os.clock(), v = v }
		end
	end
end

local function queue(key: string, v: any)
	pending[key] = if v == nil then false else v
end

local function onLocalChange(kind: string, id: any)
	if kind == "planet" then
		queue(`p{id}`, planetValue(id))
	elseif kind == "fleet" then
		local f = Galaxy.fleets[id]
		if f then
			queue(`f{id}`, Galaxy.shareFleet(f))
		end
	elseif kind == "fleetGone" then
		queue(`f{id}`, nil)
	elseif kind == "moon" then
		local hp = Galaxy.moonHp[id]
		queue(`m{id}`, if hp then { hp = hp } else { gone = Galaxy.moonGone[id] })
	end
end

-- Sends what changed: written to the map (for servers that start later) and published in
-- batches small enough for one message each.
local function flush()
	if next(pending) == nil then
		return
	end
	local batch = pending
	pending = {}
	if not online then
		return
	end
	local m = map :: MemoryStoreHashMap
	for key, v in batch do
		task.spawn(safe, function()
			if v == false then
				m:RemoveAsync(key)
			else
				m:SetAsync(key, v, GalaxyShare.ITEM_TTL)
			end
		end)
	end
	local msg: { [string]: any } = {}
	local size = 0
	local function send()
		if next(msg) then
			local body = { s = myJob, c = msg }
			safe(function()
				MessagingService:PublishAsync(topic, body)
			end)
		end
		msg = {}
		size = 0
	end
	for key, v in batch do
		local encoded = HttpService:JSONEncode(if v == false then 0 else v)
		local add = #key + #encoded + 6
		if add > GalaxyShare.MAX_MESSAGE then
			-- Too big to carry: other servers read it from the map.
			if size + #key + 6 > GalaxyShare.MAX_MESSAGE then
				send()
			end
			msg[key] = "?"
			size += #key + 6
		else
			if size + add > GalaxyShare.MAX_MESSAGE then
				send()
			end
			msg[key] = if v == false then 0 else v
			size += add
		end
	end
	send()
end

local function onMessage(packet: any)
	local data = packet.Data
	if type(data) ~= "table" or data.s == myJob then
		return
	end
	if data.to then
		-- Addressed to whoever holds a player's profile.
		local userId = data.to
		if PlayerData.get(userId) then
			GalaxyShare.receive(userId, data)
		end
		return
	end
	for key, v in data.c or {} do
		if v == "?" then
			task.spawn(function()
				local ok, full = safe(function()
					return (map :: MemoryStoreHashMap):GetAsync(key)
				end)
				if ok then
					apply(key, full)
				end
			end)
		else
			apply(key, if v == 0 then nil else v)
		end
	end
end

-- Players held on this server, shared so other servers can fight their fleets.

local function userValue(userId: number): any?
	local p = PlayerData.get(userId)
	if not p then
		return nil
	end
	local t = now()
	ProfileRules.settle(p, t)
	local fleets = {}
	for fid in p.fleets do
		local fleet = ProfileRules.fleetOf(p, fid)
		local ships = {}
		for _, s in fleet.ships do
			ProfileRules.regen(p, s, t)
			table.insert(ships, s)
		end
		fleets[fid] = { id = fid, ships = ships, bombOffUntil = fleet.bombOffUntil }
	end
	return {
		job = myJob,
		at = os.time(),
		name = p.name,
		guild = p.guild,
		shieldUntil = p.shieldUntil,
		resources = p.resources,
		fleets = fleets,
		receivedAt = p.receivedAt,
		seedLevel = ProfileRules.seedLevel(p),
		planets = #p.planets,
		accolades = p.accolades,
		stats = p.stats,
	}
end

local function publishUser(userId: number)
	if not online then
		return
	end
	local v = userValue(userId)
	if v then
		userCache[userId] = { at = os.clock(), v = v }
		safe(function()
			(map :: MemoryStoreHashMap):SetAsync(`u{userId}`, v, GalaxyShare.USER_TTL)
		end)
	end
end

local function readUser(userId: number, maxAge: number): any?
	local hit = userCache[userId]
	if hit and os.clock() - hit.at < maxAge then
		return hit.v
	end
	if not online then
		return nil
	end
	local ok, v = safe(function()
		return (map :: MemoryStoreHashMap):GetAsync(`u{userId}`)
	end)
	if ok then
		userCache[userId] = { at = os.clock(), v = v }
		return v
	end
	return if hit then hit.v else nil
end

-- Is this player's profile held by another server right now?
local function elsewhere(userId: number): boolean
	if not online or PlayerData.get(userId) then
		return false
	end
	local v = readUser(userId, 5)
	return v ~= nil and v.job ~= nil and v.job ~= myJob and os.time() - (v.at or 0) < GalaxyShare.USER_TTL
end

local function sendTo(userId: number, body: { [string]: any })
	body.s = myJob
	body.to = userId
	local encoded = HttpService:JSONEncode(body)
	if #encoded > GalaxyShare.MAX_MESSAGE then
		-- Park the full change in the map and send its key.
		local key = `r{HttpService:GenerateGUID(false)}`
		safe(function()
			(map :: MemoryStoreHashMap):SetAsync(key, body, 600)
		end)
		body = { s = myJob, to = userId, ref = key }
	end
	safe(function()
		MessagingService:PublishAsync(topic, body)
	end)
end

-- A change for a player whose profile this server holds.
function GalaxyShare.receive(userId: number, data: { [string]: any })
	if data.ref then
		local ok, full = safe(function()
			return (map :: MemoryStoreHashMap):GetAsync(data.ref)
		end)
		if not ok or type(full) ~= "table" then
			return
		end
		safe(function()
			(map :: MemoryStoreHashMap):RemoveAsync(data.ref)
		end)
		data = full
	end
	if data.kind == "release" then
		if PlayerData.release(userId) then
			userCache[userId] = nil
		end
		return
	end
	Combat.applyRemote(userId, data)
	dirtyUsers[userId] = true
end

-- Battle locks: every fleet in a battle is locked for a few seconds, galaxy-wide.

local function lock(ids: { string }): ((() -> ())?, string?)
	if not online then
		return function() end, nil
	end
	local l = locks :: MemoryStoreHashMap
	local taken = {}
	local function release()
		for _, id in taken do
			task.spawn(safe, function()
				l:RemoveAsync(id)
			end)
		end
	end
	for _, id in ids do
		local got = false
		local ok = safe(function()
			l:UpdateAsync(id, function(old)
				if old and old ~= myJob then
					return nil
				end
				got = true
				return myJob
			end, GalaxyShare.LOCK_TTL)
		end)
		if not ok then
			got = true -- the lock service is down: carry on rather than block every battle
		end
		if not got then
			release()
			return nil, "Those fleets are already in a battle"
		end
		table.insert(taken, id)
	end
	return release, nil
end

-- Leader election.

local function refreshLeader()
	if not online then
		leader = true
		return
	end
	local ok, who = safe(function()
		return (map :: MemoryStoreHashMap):UpdateAsync("leader", function(old)
			if old and old.job ~= myJob and os.time() - (old.at or 0) < GalaxyShare.LEADER_TTL then
				return nil
			end
			return { job = myJob, at = os.time() }
		end, GalaxyShare.LEADER_TTL)
	end)
	if ok then
		-- UpdateAsync returns nil when we kept someone else's entry.
		leader = who ~= nil and who.job == myJob
	end
end

-- On load: take the galaxy's live state if other servers hold it, else restore the backup
-- and share it.

local function sync()
	local ok, m = pcall(MemoryStoreService.GetHashMap, MemoryStoreService, `SeedWarGal_{Galaxy.id}`)
	local okLocks, l = pcall(MemoryStoreService.GetHashMap, MemoryStoreService, `SeedWarLock_{Galaxy.id}`)
	topic = `SeedWarGal_{Galaxy.id}`
	if ok and okLocks then
		map = m
		locks = l
		-- One read decides whether MemoryStores work here (they don't in Studio without
		-- API access).
		online = pcall(function()
			(m :: MemoryStoreHashMap):GetAsync("leader")
		end)
	end
	if not online then
		warn("[GalaxyShare] MemoryStores unavailable: this server runs the galaxy alone")
		GalaxyStore.load()
		return
	end
	local subOk = pcall(function()
		MessagingService:SubscribeAsync(topic, onMessage)
	end)
	if not subOk then
		warn("[GalaxyShare] couldn't subscribe to galaxy changes")
	end

	local items = {}
	local listed = safe(function()
		local pages = (map :: MemoryStoreHashMap):ListItemsAsync(200)
		while true do
			for _, item in pages:GetCurrentPage() do
				items[item.key] = item.value
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	refreshLeader()
	local count = 0
	for _ in items do
		count += 1
	end
	if listed and count > 1 then
		for key, v in items do
			apply(key, v)
		end
		print(`[GalaxyShare] joined galaxy {Galaxy.id}: {count} shared entries`)
	else
		GalaxyStore.load()
		for id in Galaxy.planets do
			queue(`p{id}`, planetValue(id))
		end
		for id, f in Galaxy.fleets do
			queue(`f{id}`, Galaxy.shareFleet(f))
		end
		for id, at in Galaxy.moonGone do
			queue(`m{id}`, { gone = at })
		end
		for id, hp in Galaxy.moonHp do
			if hp ~= Galaxy.map.moons[id].maxHp then
				queue(`m{id}`, { hp = hp })
			end
		end
		print(`[GalaxyShare] first server of galaxy {Galaxy.id}: restored from the backup`)
	end
end

function GalaxyShare.init()
	GalaxyStore.isLeader = GalaxyShare.isLeader
	PvE.isLeader = GalaxyShare.isLeader
	PlayerData.elsewhere = elsewhere
	PlayerData.beforeLoad = function(userId: number)
		if elsewhere(userId) then
			-- Ask the holder to let go (it won't if the player is online there).
			sendTo(userId, { kind = "release" })
			task.wait(1)
		end
	end
	Combat.lock = lock
	Combat.remote = {
		fleet = function(userId: number, fleetId: string): any?
			local v = readUser(userId, 3)
			local fleet = v and v.fleets and v.fleets[fleetId]
			if not fleet then
				return nil
			end
			return { id = fleet.id, ships = fleet.ships, bombOffUntil = fleet.bombOffUntil }
		end,
		info = function(userId: number): any?
			return readUser(userId, 3)
		end,
		send = function(userId: number, msg: { [string]: any })
			userCache[userId] = nil
			sendTo(userId, msg)
		end,
	}
	Galaxy.localChange:connect(onLocalChange)
	Galaxy.whenLoaded(sync)
	PlayerData.loaded:connect(function(userId: number)
		dirtyUsers[userId] = true
	end)
	PlayerData.released:connect(function(userId: number)
		dirtyUsers[userId] = nil
		if online then
			task.spawn(safe, function()
				(map :: MemoryStoreHashMap):RemoveAsync(`u{userId}`)
			end)
		end
	end)
end

function GalaxyShare.start()
	Galaxy.waitLoaded()
	-- Changes go out twice a second.
	task.spawn(function()
		while true do
			task.wait(GalaxyShare.FLUSH)
			flush()
		end
	end)
	-- Leader keeps its key fresh.
	task.spawn(function()
		while true do
			task.wait(GalaxyShare.LEADER_EVERY)
			refreshLeader()
		end
	end)
	-- Players held here: shared when they change (at most every 3 s) and refreshed regularly.
	local lastFull = 0
	PlayerData.settled:connect(function(userId: number)
		dirtyUsers[userId] = true
	end)
	while true do
		task.wait(3)
		local full = os.clock() - lastFull > GalaxyShare.USER_EVERY
		if full then
			lastFull = os.clock()
			for userId in PlayerData.all() do
				dirtyUsers[userId] = true
			end
		end
		for userId in table.clone(dirtyUsers) do
			dirtyUsers[userId] = nil
			task.spawn(publishUser, userId)
		end
	end
end

Players.PlayerRemoving:Connect(function(player)
	userCache[player.UserId] = nil
end)

return GalaxyShare
