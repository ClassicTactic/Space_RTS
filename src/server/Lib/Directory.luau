--!strict
-- The galaxy directory: every galaxy, its seed and how many players it holds. New players
-- join the newest galaxy with room; a full galaxy starts a new one with a fresh seed.

local Store = require(script.Parent.Store)

local Directory = {}

Directory.STORE = "SeedWarDirectory"
Directory.KEY = "galaxies"
Directory.CAPACITY = 1000 -- players per galaxy (World.PLAYERS_PER_GALAXY)
Directory.FIRST_SEED = 20261129

export type Entry = {
	id: number,
	seed: number,
	players: number,
	created: number,
}

local cache: { [number]: Entry } = {}

local function newSeed(): number
	return Random.new():NextInteger(1, 2 ^ 30)
end

-- Picks the galaxy for a new player and counts them in. Returns the galaxy entry.
function Directory.assign(): Entry?
	local chosen: Entry? = nil
	local ok = Store.update(Directory.STORE, Directory.KEY, function(old)
		local data = old or { list = {} }
		local list = data.list
		local last = list[#list]
		if not last or last.players >= Directory.CAPACITY then
			last = {
				id = #list + 1,
				seed = if #list == 0 then Directory.FIRST_SEED else newSeed(),
				players = 0,
				created = os.time(),
			}
			table.insert(list, last)
		end
		last.players += 1
		chosen = table.clone(last)
		return data
	end)
	if ok and chosen then
		cache[chosen.id] = chosen
	end
	return chosen
end

function Directory.get(id: number): Entry?
	local hit = cache[id]
	if hit then
		return hit
	end
	local ok, data = Store.get(Directory.STORE, Directory.KEY)
	if ok and data then
		for _, e in data.list do
			cache[e.id] = e
		end
	end
	return cache[id]
end

return Directory
