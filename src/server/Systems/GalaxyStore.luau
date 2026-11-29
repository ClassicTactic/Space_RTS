--!strict
-- Saves this galaxy's changes (planet owners, HP and output cuts, fleets on the map, broken
-- moons) so a server restart picks up where it left off. The map itself comes from the seed.
-- Milestone 5 moves the live copy into MemoryStores shared by every server of the galaxy;
-- this snapshot stays as the backup.

local Galaxy = require(script.Parent.Galaxy)
local Store = require(script.Parent.Parent.Lib.Store)

local GalaxyStore = {}

GalaxyStore.order = 2 -- after Galaxy builds the map, before raiders spawn
GalaxyStore.STORE = "SeedWarGalaxy"
GalaxyStore.EVERY = 120

local function key(): string
	return `g_{Galaxy.map.seed}`
end

function GalaxyStore.snapshot(): { [string]: any }
	local planets = {}
	for id, s in Galaxy.planets do
		if s.owner or s.harass > 0 or not s.raiders then
			planets[tostring(id)] = {
				o = s.owner,
				n = s.ownerName,
				g = s.guild,
				hp = math.floor(Galaxy.planetHp(id)),
				h = Galaxy.planetHarass(id),
				r = s.raiders,
			}
		end
	end
	local fleets = {}
	for _, f in Galaxy.fleets do
		if f.kind == "player" then
			table.insert(fleets, { id = f.id, o = f.owner, n = f.name, x = f.x, y = f.y, c = f.charges })
		end
	end
	local moons = {}
	for _, m in Galaxy.map.moons do
		local hp = Galaxy.moonHp[m.id]
		if hp ~= m.maxHp then
			moons[tostring(m.id)] = hp or 0
		end
	end
	return { savedAt = Galaxy.now(), planets = planets, fleets = fleets, moons = moons }
end

function GalaxyStore.restore(data: { [string]: any })
	local now = Galaxy.now()
	for k, v in data.planets or {} do
		local id = tonumber(k)
		local s = id and Galaxy.planets[id]
		if s then
			s.owner = v.o
			s.ownerName = v.n
			s.guild = v.g
			s.hp = v.hp or s.hp
			s.hpAt = now
			s.harass = v.h or 0
			s.harassAt = now
			s.raiders = v.r == true
		end
	end
	for _, v in data.fleets or {} do
		if Galaxy.free(v.x, v.y) and not Galaxy.fleets[v.id] then
			Galaxy.place({
				id = v.id,
				owner = v.o,
				name = v.n,
				kind = "player",
				x = v.x,
				y = v.y,
				charges = v.c or { full = 0, fillingSince = now },
			})
		end
	end
	for k, hp in data.moons or {} do
		local id = tonumber(k)
		if id then
			Galaxy.moonHp[id] = if hp > 0 then hp else nil
		end
	end
end

function GalaxyStore.save()
	local data = GalaxyStore.snapshot()
	Store.update(GalaxyStore.STORE, key(), function()
		return data
	end)
end

function GalaxyStore.init()
	local ok, data = Store.get(GalaxyStore.STORE, key())
	if ok and type(data) == "table" then
		GalaxyStore.restore(data)
	end
end

function GalaxyStore.start()
	game:BindToClose(function()
		GalaxyStore.save()
	end)
	while true do
		task.wait(GalaxyStore.EVERY)
		GalaxyStore.save()
	end
end

return GalaxyStore
