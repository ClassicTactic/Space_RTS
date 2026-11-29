--!strict
-- Builds a galaxy's planets and moons from a seed. The same seed gives the same map on every
-- server, so only the seed and what changed (owners, HP, output cuts) ever need saving.
-- Layout follows the map design board: square layer bands around a black hole, planets
-- that grow toward the core, and 5 colossi about 40 tiles from the centre.

local Layers = require("../Config/Layers")
local Resources = require("../Config/Resources")
local World = require("../Config/World")
local Grid = require("./Grid")
local Rng = require("./Rng")
local Economy = require("./Economy")

export type Planet = {
	id: number,
	x: number, -- top-left tile of the planet's block
	y: number,
	size: number, -- the block is size x size tiles
	layer: number, -- 1 = starting band ... 6 = core shell, 7 = colossus
	specialty: number, -- index into Resources.NAMES
	output: { number }, -- per minute, before bombardment cuts
	maxHp: number,
	starting: boolean, -- reserved for new players
	needsGuild: boolean, -- more contact tiles than one player's fleet cap
}

export type Moon = {
	id: number,
	planet: number,
	x: number,
	y: number,
	maxHp: number,
}

export type Map = {
	seed: number,
	planets: { Planet },
	moons: { Moon },
}

export type Index = {
	blockAt: { [number]: number }, -- tile key -> planet id
	contactAt: { [number]: number }, -- tile key -> planet id
	moonAt: { [number]: number }, -- tile key -> moon id
	byChunk: { [number]: { number } }, -- chunk key -> planet ids (by top-left tile)
	moonsByChunk: { [number]: { number } },
}

local Galaxy = {}

-- Contact tiles: every tile that touches the block edge to edge (4 x size of them).
function Galaxy.contactTiles(p: Planet): { { number } }
	local out = {}
	for i = 0, p.size - 1 do
		table.insert(out, { p.x + i, p.y - 1 })
		table.insert(out, { p.x + i, p.y + p.size })
		table.insert(out, { p.x - 1, p.y + i })
		table.insert(out, { p.x + p.size, p.y + i })
	end
	return out
end

function Galaxy.blockTiles(p: Planet): { { number } }
	local out = {}
	for dy = 0, p.size - 1 do
		for dx = 0, p.size - 1 do
			table.insert(out, { p.x + dx, p.y + dy })
		end
	end
	return out
end

-- The largest planet one player can encircle alone: 2 fleets per seed level, up to level 11.
local SOLO_CONTACT_LIMIT = 22

function Galaxy.needsGuild(size: number): boolean
	return 4 * size > SOLO_CONTACT_LIMIT
end

-- True when the planet's block, its contact ring and a one-tile gap are all free and on the map.
local function fits(taken: { [number]: boolean }, x: number, y: number, size: number): boolean
	for ty = y - 2, y + size + 1 do
		for tx = x - 2, x + size + 1 do
			if not Grid.inside(tx, ty) then
				return false
			end
			if taken[Grid.key(tx, ty)] then
				return false
			end
		end
	end
	-- The ring itself must stay out of the black hole.
	for ty = y - 1, y + size do
		for tx = x - 1, x + size do
			if Grid.inBlackHole(tx, ty) then
				return false
			end
		end
	end
	return true
end

local function claim(taken: { [number]: boolean }, x: number, y: number, size: number)
	for ty = y - 1, y + size do
		for tx = x - 1, x + size do
			taken[Grid.key(tx, ty)] = true
		end
	end
end

local function makePlanet(rng: Rng.Rng, id: number, x: number, y: number, size: number, layer: number): Planet
	local def = Layers.LIST[layer]
	local specialty = Rng.weighted(rng, Resources.PLANET_SHARE)
	local output = Economy.rollOutput(specialty, def.outputMult, function(lo, hi)
		return Rng.range(rng, lo, hi)
	end)
	return {
		id = id,
		x = x,
		y = y,
		size = size,
		layer = layer,
		specialty = specialty,
		output = output,
		maxHp = def.planetHp,
		starting = layer == Layers.STARTING_BAND,
		needsGuild = Galaxy.needsGuild(size),
	}
end

-- Places planets for one band by trying random spots until the target is met or the band is full.
local function fillBand(rng: Rng.Rng, taken: { [number]: boolean }, planets: { Planet }, layer: number)
	local def = Layers.LIST[layer]
	local inner, outer = def.innerTiles, def.outerTiles
	local placed = 0
	local tries = 0
	local maxTries = def.targetPlanets * 80
	while placed < def.targetPlanets and tries < maxTries do
		tries += 1
		local size = Rng.int(rng, def.planetSize[1], def.planetSize[2])
		-- Pick a ring distance in the band, then a spot on that square ring.
		local r = Rng.int(rng, inner, outer - 1)
		local side = Rng.int(rng, 1, 4)
		local along = Rng.int(rng, -r, r)
		local cx, cy
		if side == 1 then
			cx, cy = along, -r
		elseif side == 2 then
			cx, cy = along, r
		elseif side == 3 then
			cx, cy = -r, along
		else
			cx, cy = r, along
		end
		-- Centre the block on the chosen tile.
		local x = math.floor(Grid.CENTRE + cx - size / 2 + 0.5)
		local y = math.floor(Grid.CENTRE + cy - size / 2 + 0.5)
		local mid = x + (size - 1) / 2
		local midY = y + (size - 1) / 2
		if Grid.layerAt(math.floor(mid), math.floor(midY)) == layer and fits(taken, x, y, size) then
			claim(taken, x, y, size)
			table.insert(planets, makePlanet(rng, #planets + 1, x, y, size, layer))
			placed += 1
		end
	end
end

local function placeMoons(rng: Rng.Rng, taken: { [number]: boolean }, map: Map)
	for _, p in map.planets do
		if not p.starting and Rng.next(rng) < World.MOONS_PER_PLANET then
			-- Try a few spots just outside the planet's gap.
			for _ = 1, 12 do
				local x = Rng.int(rng, p.x - 4, p.x + p.size + 3)
				local y = Rng.int(rng, p.y - 4, p.y + p.size + 3)
				if Grid.inside(x, y) and not taken[Grid.key(x, y)] and not Grid.inBlackHole(x, y) then
					taken[Grid.key(x, y)] = true
					table.insert(map.moons, {
						id = #map.moons + 1,
						planet = p.id,
						x = x,
						y = y,
						maxHp = p.maxHp * World.MOON_HP_SHARE,
					})
					break
				end
			end
		end
	end
end

function Galaxy.generate(seed: number): Map
	local rng = Rng.new(seed)
	local taken: { [number]: boolean } = {}
	local map: Map = { seed = seed, planets = {}, moons = {} }

	-- Colossi first, evenly spaced around the core.
	local colossi = Layers.LIST[Layers.COLOSSI]
	local radius = (colossi.innerTiles + colossi.outerTiles) / 2
	local turn = Rng.next(rng) * math.pi * 2
	for i = 1, colossi.targetPlanets do
		local size = colossi.planetSize[1]
		local a = turn + (i - 1) / colossi.targetPlanets * math.pi * 2
		local x = math.floor(Grid.CENTRE + math.cos(a) * radius - size / 2 + 0.5)
		local y = math.floor(Grid.CENTRE + math.sin(a) * radius - size / 2 + 0.5)
		if fits(taken, x, y, size) then
			claim(taken, x, y, size)
			table.insert(map.planets, makePlanet(rng, #map.planets + 1, x, y, size, Layers.COLOSSI))
		end
	end

	-- Then each band from the core outward, so the crowded bands get first pick.
	for layer = Layers.COLOSSI - 1, 1, -1 do
		fillBand(rng, taken, map.planets, layer)
	end

	placeMoons(rng, taken, map)
	return map
end

function Galaxy.index(map: Map): Index
	local idx: Index = { blockAt = {}, contactAt = {}, moonAt = {}, byChunk = {}, moonsByChunk = {} }
	for _, p in map.planets do
		for _, t in Galaxy.blockTiles(p) do
			idx.blockAt[Grid.key(t[1], t[2])] = p.id
		end
		for _, t in Galaxy.contactTiles(p) do
			idx.contactAt[Grid.key(t[1], t[2])] = p.id
		end
		local ck = Grid.chunkKey(Grid.chunkOf(p.x, p.y))
		local list = idx.byChunk[ck]
		if not list then
			list = {}
			idx.byChunk[ck] = list
		end
		table.insert(list, p.id)
	end
	for _, m in map.moons do
		idx.moonAt[Grid.key(m.x, m.y)] = m.id
		local ck = Grid.chunkKey(Grid.chunkOf(m.x, m.y))
		local list = idx.moonsByChunk[ck]
		if not list then
			list = {}
			idx.moonsByChunk[ck] = list
		end
		table.insert(list, m.id)
	end
	return idx
end

-- Tiles a fleet can never stand on: planet blocks, the black hole and the map edge.
function Galaxy.solid(idx: Index, x: number, y: number): boolean
	if not Grid.inside(x, y) or Grid.inBlackHole(x, y) then
		return true
	end
	local k = Grid.key(x, y)
	return idx.blockAt[k] ~= nil or idx.moonAt[k] ~= nil
end

return Galaxy
