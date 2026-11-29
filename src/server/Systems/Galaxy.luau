--!strict
-- The galaxy this server runs: the map (rebuilt from its seed), what has changed on each
-- planet, and every fleet on the map with the tile it stands on.
-- Phones generate the same map from the seed, so only changes are sent to them, a chunk at a
-- time, for the chunks they are looking at.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local GalaxyRules = (require :: any)(Rules:WaitForChild("Galaxy"))
local Grid = (require :: any)(Rules:WaitForChild("Grid"))
local Timers = (require :: any)(Rules:WaitForChild("Timers"))
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))
local Combat = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Combat"))
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))

local Signal = (require :: any)(Shared:WaitForChild("Signal"))

local Net = require(script.Parent.Net)

export type Step = { number }

export type Move = {
	path: { Step },
	from: Step,
	startedAt: number,
}

export type MapFleet = {
	id: string,
	owner: number, -- Roblox user id; 0 for raiders and other neutral forces
	name: string,
	kind: string, -- "player" | "raider" | "defender"
	x: number,
	y: number,
	move: Move?,
	dest: Step?,
	charges: { full: number, fillingSince: number },
	planet: number?, -- for raiders: the planet they guard
	stepsTaken: number?,
	remote: boolean?, -- controlled by another server of this galaxy
	tag: string?, -- the owner's guild tag, shown next to the name
	guild: string?, -- the owner's guild id
}

export type PlanetState = {
	owner: number?, -- user id
	ownerName: string?,
	guild: string?,
	hp: number,
	hpAt: number, -- when hp was last set; HP regenerates from here while nobody attacks
	harass: number, -- % output cut by bombardment
	harassAt: number,
	lastHitAt: number,
	raiders: boolean,
}

local Galaxy = {}

Galaxy.order = 1

Galaxy.DEFAULT_SEED = 20261129

Galaxy.id = 0 -- which galaxy this server runs (from the galaxy directory); 0 until loaded
Galaxy.loaded = false
Galaxy.ready = false -- loaded and synced with the other servers of the galaxy
Galaxy.map = nil :: any
Galaxy.idx = nil :: any
Galaxy.planets = {} :: { [number]: PlanetState }
Galaxy.moonHp = {} :: { [number]: number }
Galaxy.moonGone = {} :: { [number]: number } -- moon id -> when it was looted to nothing
Galaxy.fleets = {} :: { [string]: MapFleet }

local occupied: { [number]: string } = {} -- tile key -> fleet id
local watching: { [Player]: { [number]: boolean } } = {}
local onLoad: { () -> () } = {}

-- Fired for every local change, so the shared galaxy (GalaxyShare) can pass it on to the
-- other servers of this galaxy: (kind: "fleet" | "fleetGone" | "planet", id).
Galaxy.localChange = Signal.new()
-- Fired with (fleet) when another server starts or changes a fleet's move.
Galaxy.remoteMoved = Signal.new()
-- True while applying a change that came from another server (so it isn't sent back).
local applyingRemote = false

function Galaxy.now(): number
	return workspace:GetServerTimeNow()
end

function Galaxy.planet(id: number): any
	return Galaxy.map.planets[id]
end

-- Planet HP now, counting regeneration since it was last hit.
function Galaxy.planetHp(id: number): number
	local p = Galaxy.map.planets[id]
	local s = Galaxy.planets[id]
	local regen = math.max(0, Galaxy.now() - math.max(s.hpAt, s.lastHitAt + Combat.OUT_OF_COMBAT))
	return math.min(p.maxHp, s.hp + regen / 60 * Combat.PLANET_REGEN_PER_MIN)
end

-- Output cut now, recovering after the shelling stops.
function Galaxy.planetHarass(id: number): number
	local s = Galaxy.planets[id]
	local since = math.max(0, Galaxy.now() - s.harassAt)
	return math.max(0, s.harass - since / 60 * Combat.HARASS_RECOVER_PER_MIN)
end

function Galaxy.occupant(x: number, y: number): MapFleet?
	local id = occupied[Grid.key(x, y)]
	return if id then Galaxy.fleets[id] else nil
end

function Galaxy.solid(x: number, y: number): boolean
	return GalaxyRules.solid(Galaxy.idx, x, y)
end

function Galaxy.free(x: number, y: number): boolean
	return not Galaxy.solid(x, y) and occupied[Grid.key(x, y)] == nil
end

-- For paths: solid tiles and other fleets block; the fleet's own tile doesn't.
function Galaxy.blockedFor(f: MapFleet): (number, number) -> boolean
	return function(x: number, y: number): boolean
		if Galaxy.solid(x, y) then
			return true
		end
		local id = occupied[Grid.key(x, y)]
		return id ~= nil and id ~= f.id
	end
end

-- The nearest free tile to (x, y), searching outward ring by ring.
function Galaxy.freeTileNear(x: number, y: number, maxRing: number?): (number?, number?)
	for r = 0, maxRing or 30 do
		for dy = -r, r do
			for dx = -r, r do
				if math.max(math.abs(dx), math.abs(dy)) == r then
					local tx, ty = x + dx, y + dy
					if Galaxy.free(tx, ty) then
						return tx, ty
					end
				end
			end
		end
	end
	return nil, nil
end

function Galaxy.contactTiles(planetId: number): { Step }
	return GalaxyRules.contactTiles(Galaxy.map.planets[planetId])
end

function Galaxy.contactPlanet(x: number, y: number): number?
	return Galaxy.idx.contactAt[Grid.key(x, y)]
end

-- Fleets that touch (x, y) edge to edge.
function Galaxy.neighbours(x: number, y: number): { MapFleet }
	local out = {}
	for _, d in Grid.EDGE do
		local f = Galaxy.occupant(x + d[1], y + d[2])
		if f then
			table.insert(out, f)
		end
	end
	return out
end

-- What a phone needs to draw a fleet.
function Galaxy.fleetView(f: MapFleet): { [string]: any }
	return {
		id = f.id,
		owner = f.owner,
		name = f.name,
		kind = f.kind,
		x = f.x,
		y = f.y,
		move = f.move,
		charges = f.charges,
		tag = f.tag,
		guild = f.guild,
	}
end

function Galaxy.planetView(id: number): { [string]: any }
	local s = Galaxy.planets[id]
	return {
		id = id,
		owner = s.owner,
		ownerName = s.ownerName,
		guild = s.guild,
		hp = Galaxy.planetHp(id),
		harass = Galaxy.planetHarass(id),
		raiders = s.raiders,
	}
end

local function chunkOfFleet(f: MapFleet): number
	return Grid.chunkKey(Grid.chunkOf(f.x, f.y))
end

local function sendToWatchers(chunks: { number }, kind: string, data: any)
	for player, set in watching do
		for _, ck in chunks do
			if set[ck] then
				Net.push(player, kind, data)
				break
			end
		end
	end
end

-- Tell every phone looking at the fleet (and its owner) that it changed.
function Galaxy.fleetChanged(f: MapFleet, oldChunk: number?)
	if not applyingRemote then
		Galaxy.localChange:fire("fleet", f.id)
	end
	local chunks = { chunkOfFleet(f) }
	if oldChunk and oldChunk ~= chunks[1] then
		table.insert(chunks, oldChunk)
	end
	-- A moving fleet shows in the chunks along its path too.
	if f.move then
		local last = f.move.path[#f.move.path]
		if last then
			table.insert(chunks, Grid.chunkKey(Grid.chunkOf(last[1], last[2])))
		end
	end
	local view = Galaxy.fleetView(f)
	sendToWatchers(chunks, NetDefs.PUSHES.fleet, view)
	local owner = if f.owner > 0 then Players:GetPlayerByUserId(f.owner) else nil
	if owner and not (watching[owner] and watching[owner][chunks[1]]) then
		Net.push(owner, NetDefs.PUSHES.fleet, view)
	end
end

function Galaxy.planetChanged(id: number)
	if not applyingRemote then
		Galaxy.localChange:fire("planet", id)
	end
	local p = Galaxy.map.planets[id]
	sendToWatchers({ Grid.chunkKey(Grid.chunkOf(p.x, p.y)) }, NetDefs.PUSHES.planet, Galaxy.planetView(id))
end

function Galaxy.place(f: MapFleet)
	assert(Galaxy.free(f.x, f.y), "tile taken")
	Galaxy.fleets[f.id] = f
	occupied[Grid.key(f.x, f.y)] = f.id
	Galaxy.fleetChanged(f)
end

function Galaxy.remove(id: string)
	local f = Galaxy.fleets[id]
	if not f then
		return
	end
	if occupied[Grid.key(f.x, f.y)] == id then
		occupied[Grid.key(f.x, f.y)] = nil
	end
	Galaxy.fleets[id] = nil
	if not applyingRemote then
		Galaxy.localChange:fire("fleetGone", id)
	end
	local data = { id = id }
	sendToWatchers({ chunkOfFleet(f) }, NetDefs.PUSHES.fleetGone, data)
	local owner = if f.owner > 0 then Players:GetPlayerByUserId(f.owner) else nil
	if owner then
		Net.push(owner, NetDefs.PUSHES.fleetGone, data)
	end
end

-- Moves a fleet's tile in the occupancy map. Callers make sure the tile is free.
function Galaxy.setTile(f: MapFleet, x: number, y: number)
	local k = Grid.key(f.x, f.y)
	if occupied[k] == f.id then
		occupied[k] = nil
	end
	f.x, f.y = x, y
	occupied[Grid.key(x, y)] = f.id
end

function Galaxy.foldCharges(f: MapFleet): (number, number?)
	return Timers.chargesNow(f.charges, Galaxy.now(), World.FOLD_CHARGES, World.FOLD_RECHARGE)
end

function Galaxy.fleetsOf(userId: number): { MapFleet }
	local out = {}
	for _, f in Galaxy.fleets do
		if f.owner == userId then
			table.insert(out, f)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- Everything in one chunk: planet changes, moons and fleets.
local function chunkState(ck: number): { [string]: any }
	local planets = {}
	for _, id in Galaxy.idx.byChunk[ck] or {} do
		local s = Galaxy.planets[id]
		if s.owner or s.raiders or s.harass > 0 or s.hp < Galaxy.map.planets[id].maxHp then
			table.insert(planets, Galaxy.planetView(id))
		end
	end
	local moons = {}
	for _, id in Galaxy.idx.moonsByChunk[ck] or {} do
		local hp = Galaxy.moonHp[id]
		if hp then
			table.insert(moons, { id = id, hp = hp })
		end
	end
	local fleets = {}
	local cx, cy = ck % 256, ck // 256
	local size = World.CHUNK_TILES
	for y = cy * size + 1, cy * size + size do
		for x = cx * size + 1, cx * size + size do
			local id = occupied[Grid.key(x, y)]
			if id then
				table.insert(fleets, Galaxy.fleetView(Galaxy.fleets[id]))
			end
		end
	end
	return { key = ck, planets = planets, moons = moons, fleets = fleets }
end

local MAX_WATCHED = 64

local function onWatch(player: Player, keys: { number }): { any }
	if not Galaxy.loaded then
		return {}
	end
	if #keys > MAX_WATCHED then
		Net.fail("Too many chunks")
	end
	local set: { [number]: boolean } = {}
	local out = {}
	local before = watching[player] or {}
	for _, ck in keys do
		local cx, cy = ck % 256, ck // 256
		if cx >= 0 and cy >= 0 and cx < Grid.CHUNKS and cy < Grid.CHUNKS then
			set[ck] = true
			-- Only send chunks the phone wasn't already watching.
			if not before[ck] then
				table.insert(out, chunkState(ck))
			end
		end
	end
	watching[player] = set
	return out
end

-- The far-zoom heat map: owned planets and fleets per chunk.
local function onHeat(player: Player): { [string]: any }
	if not Galaxy.loaded then
		return { planets = {}, fleets = {}, mine = {} }
	end
	local planets: { [number]: number } = {}
	local mine: { [number]: number } = {}
	for id, s in Galaxy.planets do
		if s.owner then
			local p = Galaxy.map.planets[id]
			local ck = Grid.chunkKey(Grid.chunkOf(p.x, p.y))
			planets[ck] = (planets[ck] or 0) + 1
			if s.owner == player.UserId then
				mine[ck] = (mine[ck] or 0) + 1
			end
		end
	end
	local fleets: { [number]: number } = {}
	for _, f in Galaxy.fleets do
		if f.kind == "player" then
			local ck = chunkOfFleet(f)
			fleets[ck] = (fleets[ck] or 0) + 1
		end
	end
	-- Remote tables need string keys when sparse.
	local function stringKeys(t: { [number]: number }): { [string]: number }
		local o = {}
		for k, v in t do
			o[tostring(k)] = v
		end
		return o
	end
	return { planets = stringKeys(planets), fleets = stringKeys(fleets), mine = stringKeys(mine) }
end

function Galaxy.init()
	Net.on("watch", onWatch)
	Net.on("heat", onHeat)
	Players.PlayerRemoving:Connect(function(player)
		watching[player] = nil
	end)
end

-- Runs `fn` once the galaxy is loaded (right away if it already is). Callbacks run in the
-- order they were added, so restoring saved state can go before raiders spawn.
function Galaxy.whenLoaded(fn: () -> ())
	if Galaxy.ready then
		task.spawn(fn)
	else
		table.insert(onLoad, fn)
	end
end

-- Waits until the galaxy is loaded and every load callback (shared state, raiders) has run.
function Galaxy.waitLoaded()
	while not Galaxy.ready do
		task.wait(0.1)
	end
end

-- Loads the galaxy this server runs. Called once, by the router, when the first player's
-- galaxy is known.
function Galaxy.open(id: number, seed: number)
	if Galaxy.loaded then
		return
	end
	Galaxy.id = id
	Galaxy.load(seed)
	Galaxy.loaded = true
	while #onLoad > 0 do
		local fn = table.remove(onLoad, 1) :: () -> ()
		local ok, err = pcall(fn)
		if not ok then
			warn(`[Galaxy] load callback failed: {err}`)
		end
	end
	Galaxy.ready = true
	print(`[Galaxy] running galaxy {id} (seed {seed})`)
end

-- Applies a fleet from another server: placed, moved or (view = nil) removed.
function Galaxy.applyRemoteFleet(id: string, view: { [string]: any }?)
	applyingRemote = true
	local ok, err = pcall(function()
		local f = Galaxy.fleets[id]
		if not view then
			if f then
				Galaxy.remove(id)
			end
			return
		end
		if f then
			local oldChunk = chunkOfFleet(f)
			if (f.x ~= view.x or f.y ~= view.y) and Galaxy.free(view.x, view.y) then
				Galaxy.setTile(f, view.x, view.y)
			end
			f.move = view.move
			f.dest = view.dest
			f.stepsTaken = 0
			f.charges = view.charges or f.charges
			f.name = view.name or f.name
			f.tag = view.tag
			f.guild = view.guild
			f.remote = true
			Galaxy.fleetChanged(f, oldChunk)
			Galaxy.remoteMoved:fire(f)
		elseif Galaxy.free(view.x, view.y) then
			Galaxy.place({
				id = id,
				owner = view.owner,
				name = view.name,
				kind = view.kind,
				x = view.x,
				y = view.y,
				move = view.move,
				dest = view.dest,
				charges = view.charges or { full = 0, fillingSince = 0 },
				planet = view.planet,
				tag = view.tag,
				guild = view.guild,
				remote = true,
			})
			local placed = Galaxy.fleets[id]
			if placed then
				Galaxy.remoteMoved:fire(placed)
			end
		end
	end)
	applyingRemote = false
	if not ok then
		warn(`[Galaxy] remote fleet {id}: {err}`)
	end
end

-- Applies a planet's state from another server.
function Galaxy.applyRemotePlanet(id: number, state: { [string]: any })
	local s = Galaxy.planets[id]
	if not s then
		return
	end
	applyingRemote = true
	for k, v in state do
		(s :: any)[k] = v
	end
	Galaxy.planetChanged(id)
	applyingRemote = false
end

-- Sets a moon's HP (nil = looted to nothing), tells every player and the other servers.
function Galaxy.setMoonHp(id: number, hp: number?, goneAt: number?)
	Galaxy.moonHp[id] = hp
	Galaxy.moonGone[id] = if hp == nil then (goneAt or Galaxy.now()) else nil
	Net.pushAll(NetDefs.PUSHES.moon, { id = id, hp = hp })
	if not applyingRemote then
		Galaxy.localChange:fire("moon", id)
	end
end

-- Applies a moon from another server.
function Galaxy.applyRemoteMoon(id: number, hp: number?, goneAt: number?)
	applyingRemote = true
	Galaxy.setMoonHp(id, hp, goneAt)
	applyingRemote = false
end

-- The state of a fleet that other servers need to show and path around it.
function Galaxy.shareFleet(f: MapFleet): { [string]: any }
	return {
		owner = f.owner,
		name = f.name,
		kind = f.kind,
		x = f.x,
		y = f.y,
		move = f.move,
		dest = f.dest,
		charges = f.charges,
		planet = f.planet,
		tag = f.tag,
		guild = f.guild,
	}
end

-- Builds the map and fresh planet state for a seed.
function Galaxy.load(seed: number)
	table.clear(Galaxy.planets)
	table.clear(Galaxy.moonHp)
	table.clear(Galaxy.moonGone)
	Galaxy.map = GalaxyRules.generate(seed)
	Galaxy.idx = GalaxyRules.index(Galaxy.map)
	local now = Galaxy.now()
	for _, p in Galaxy.map.planets do
		Galaxy.planets[p.id] = {
			owner = nil,
			ownerName = nil,
			guild = nil,
			hp = p.maxHp,
			hpAt = now,
			harass = 0,
			harassAt = now,
			lastHitAt = 0,
			raiders = not p.starting,
		}
	end
	for _, m in Galaxy.map.moons do
		Galaxy.moonHp[m.id] = m.maxHp
	end
end

return Galaxy
