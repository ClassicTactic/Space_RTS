--!strict
local Economy = require("../src/shared/Rules/Economy")
local Ships = require("../src/shared/Config/Ships")

return function(T)
	T.describe("Economy", function()
		T.it("rolls output inside the specialty range times the layer", function()
			local out = Economy.rollOutput(4, 3, function(lo, _hi)
				return lo
			end)
			T.list(out, { 225, 1050, 1050, 1500 })
		end)
		T.it("cuts output by the bombardment percentage", function()
			T.list(Economy.yields({ 100, 200, 300, 400 }, 20), { 80, 160, 240, 320 })
		end)
		T.it("totals the starting fleet's upkeep", function()
			local ships = {}
			for i, kind in Ships.START_FLEET do
				table.insert(ships, { id = tostring(i), kind = kind, level = 1 })
			end
			T.list(Economy.upkeepTotal(ships), { 17, 0, 40, 70 })
		end)
		T.it("settles income and upkeep over time", function()
			local r = Economy.settle(
				{ 1000, 0, 0, 1000 },
				{ 0, 0, 0, 0 },
				{ { id = "r", kind = "railgun", level = 1 } },
				600,
				false
			)
			T.list(r.resources, { 990, 0, 0, 900 })
			T.equal(#r.lost, 0)
		end)
		T.it("destroys the cheapest ship every 3 seconds while a resource is empty", function()
			local ships =
				{ { id = "w", kind = "warship", level = 1 }, { id = "r", kind = "railgun", level = 1 } }
			local r = Economy.settle({ 0, 0, 0, 10 }, { 0, 0, 0, 0 }, ships, 600, false)
			T.equal(#r.lost, 2)
			T.equal(r.lost[1].id, "r")
			T.equal(r.lost[2].id, "w")
			T.near(r.resources[4], 8.5)
		end)
		T.it("pauses upkeep under the new player shield", function()
			local r = Economy.settle(
				{ 0, 0, 0, 0 },
				{ 0, 0, 0, 0 },
				{ { id = "r", kind = "railgun", level = 1 } },
				3600,
				true
			)
			T.equal(#r.lost, 0)
		end)
		T.it("keeps resources up to the defeat floor", function()
			T.list(Economy.defeatFloor({ 500, 9000, 2000, 9999 }), { 500, 2000, 2000, 5000 })
		end)
	end)
end
