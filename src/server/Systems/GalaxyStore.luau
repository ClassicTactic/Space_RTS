--!strict
-- Saves this galaxy's changes (planet owners, HP and output cuts, fleets on the map, broken
-- moons) so a server restart picks up where it left off. The map itself comes from the seed.
-- The live copy sits in MemoryStores shared by every server of the galaxy (GalaxyShare);
-- this snapshot is the backup, written by the galaxy's leader server only.

local Galaxy = require(script.Parent.Galaxy)
local Store = require(script.Parent.Parent.Lib.Store)

local GalaxyStore = {}

GalaxyStore.order = 2 -- after Galaxy builds the map, before raiders spawn
GalaxyStore.STORE = "SeedWarGalaxy"
GalaxyStore.EVERY = 120

-- Whether this server writes the snapshot. GalaxyShare sets it to its leader check.
GalaxyStore.isLeader = function(): boolean
	return true
end

local function key(): string
	return `g_{Galaxy.id}_{Galaxy.map.seed}`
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
			moons[tostring(m.id)] = if hp then hp else -(Galaxy.moonGone[m.id] or 0)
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
			if hp > 0 then
				Galaxy.moonHp[id] = hp
			else
				Galaxy.moonHp[id] = nil
				Galaxy.moonGone[id] = if hp < 0 then -hp else now
			end
		end
	end
end

function GalaxyStore.save()
	if not Galaxy.loaded or not GalaxyStore.isLeader() then
		return
	end
	local data = GalaxyStore.snapshot()
	Store.update(GalaxyStore.STORE, key(), function()
		return data
	end)
end

-- Restores the last snapshot. GalaxyShare calls it when no other server holds the galaxy.
function GalaxyStore.load(): boolean
	local ok, data = Store.get(GalaxyStore.STORE, key())
	if ok and type(data) == "table" then
		GalaxyStore.restore(data)
		return true
	end
	return false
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
