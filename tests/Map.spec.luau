--!strict
local Grid = require("../src/shared/Rules/Grid")
local Galaxy = require("../src/shared/Rules/Galaxy")
local Path = require("../src/shared/Rules/Path")
local Rng = require("../src/shared/Rules/Rng")
local Layers = require("../src/shared/Config/Layers")

return function(T)
	T.describe("Rng", function()
		T.it("gives the same numbers for the same seed", function()
			local a, b = Rng.new(7), Rng.new(7)
			for _ = 1, 20 do
				T.equal(Rng.next(a), Rng.next(b))
			end
		end)
		T.it("keeps ints in range", function()
			local r = Rng.new(99)
			for _ = 1, 500 do
				local v = Rng.int(r, 3, 5)
				T.truthy(v >= 3 and v <= 5, "out of range")
			end
		end)
	end)

	T.describe("Grid", function()
		T.it("puts the centre in the black hole and the edge in the starting band", function()
			T.equal(Grid.layerAt(290, 290), 0)
			T.equal(Grid.layerAt(1, 1), 1)
			T.equal(Grid.layerAt(290, 290 - 120), 4) -- ring 120 is the mid belt
		end)
		T.it("only counts edge contact", function()
			T.truthy(Grid.edgeTouching(5, 5, 6, 5))
			T.truthy(not Grid.edgeTouching(5, 5, 6, 6))
		end)
		T.it("round-trips tile keys", function()
			local x, y = Grid.unkey(Grid.key(123, 456))
			T.equal(x, 123)
			T.equal(y, 456)
		end)
	end)

	local map = Galaxy.generate(12345)
	local idx = Galaxy.index(map)

	T.describe("Galaxy", function()
		T.it("is the same for the same seed", function()
			local again = Galaxy.generate(12345)
			T.equal(#again.planets, #map.planets)
			T.equal(again.planets[100].x, map.planets[100].x)
			T.equal(again.planets[100].output[2], map.planets[100].output[2])
		end)
		T.it("fills every layer to its target", function()
			local counts = {}
			for _, p in map.planets do
				counts[p.layer] = (counts[p.layer] or 0) + 1
			end
			for i, def in Layers.LIST do
				T.truthy((counts[i] or 0) >= def.targetPlanets * 0.95, `layer {i} has {counts[i]}`)
			end
		end)
		T.it("never overlaps planets or their contact rings", function()
			local seen: { [number]: boolean } = {}
			for _, p in map.planets do
				for _, t in Galaxy.blockTiles(p) do
					local k = Grid.key(t[1], t[2])
					T.truthy(not seen[k], "planets overlap")
					seen[k] = true
				end
			end
			for _, p in map.planets do
				for _, t in Galaxy.contactTiles(p) do
					T.truthy(not seen[Grid.key(t[1], t[2])], "a contact tile is inside a planet")
				end
			end
		end)
		T.it("gives a planet 4 contact tiles per block side tile", function()
			local p = map.planets[1]
			T.equal(#Galaxy.contactTiles(p), 4 * p.size)
		end)
		T.it("marks size 6 and up as guild planets", function()
			T.truthy(not Galaxy.needsGuild(5))
			T.truthy(Galaxy.needsGuild(6))
			T.truthy(Galaxy.needsGuild(7))
		end)
		T.it("indexes planet blocks as solid", function()
			local p = map.planets[1]
			T.truthy(Galaxy.solid(idx, p.x, p.y))
			local c = Galaxy.contactTiles(p)[1]
			T.truthy(not Galaxy.solid(idx, c[1], c[2]))
		end)
		T.it("places moons with half their planet's HP", function()
			T.truthy(#map.moons > 0)
			local m = map.moons[1]
			T.equal(m.maxHp, map.planets[m.planet].maxHp / 2)
		end)
	end)

	T.describe("Path", function()
		local function open(_x: number, _y: number)
			return false
		end
		T.it("goes straight on an open map", function()
			local p = Path.find(10, 10, 15, 10, open) :: { { number } }
			T.equal(#p, 5)
			T.list(p[5], { 15, 10 })
		end)
		T.it("moves diagonally", function()
			local p = Path.find(10, 10, 14, 14, open) :: { { number } }
			T.equal(#p, 4)
		end)
		T.it("walks around a wall", function()
			local function wall(x: number, y: number)
				return x == 12 and y >= 5 and y <= 15
			end
			local p = Path.find(10, 10, 14, 10, wall) :: { { number } }
			for _, s in p do
				T.truthy(not wall(s[1], s[2]), "path goes through the wall")
			end
			T.truthy(#p > 4)
		end)
		T.it("returns nil when the goal is blocked", function()
			T.equal(
				Path.find(1, 1, 3, 3, function(x, y)
					return x == 3 and y == 3
				end),
				nil
			)
		end)
		T.it("works out where a fleet is from the clock", function()
			local m = { from = { 1, 1 }, path = { { 2, 1 }, { 3, 1 }, { 4, 1 } }, startedAt = 100 }
			T.list(Path.tileAt(m, 100), { 1, 1 })
			T.list(Path.tileAt(m, 105), { 2, 1 })
			T.list(Path.tileAt(m, 112), { 3, 1 })
			T.list(Path.tileAt(m, 999), { 4, 1 })
			T.equal(Path.arrivesAt(m), 115)
		end)
		T.it("finds a rim-to-core path on the real map", function()
			local start = map.planets[#map.planets] -- a starting band planet
			local c = Galaxy.contactTiles(start)[1]
			local core = map.planets[1] -- a colossus
			local goal = Galaxy.contactTiles(core)[1]
			local p = Path.find(c[1], c[2], goal[1], goal[2], function(x, y)
				return Galaxy.solid(idx, x, y)
			end)
			T.truthy(p ~= nil, "no path from rim to core")
		end)
	end)
end
