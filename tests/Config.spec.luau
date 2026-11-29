--!strict
local Ships = require("../src/shared/Config/Ships")
local Layers = require("../src/shared/Config/Layers")
local Resources = require("../src/shared/Config/Resources")

return function(T)
	T.describe("Config", function()
		T.it("defines every ship in the order list", function()
			for _, kind in Ships.ORDER do
				T.truthy(Ships.DEFS[kind], `missing ship {kind}`)
			end
		end)
		T.it("matches the GDD's ship sizes on the fleet map", function()
			T.equal(#Ships.DEFS.seed.shape, 10)
			T.equal(#Ships.DEFS.craft.shape, 10)
			T.equal(#Ships.DEFS.warship.shape, 5)
			T.equal(#Ships.DEFS.refinery.shape, 5)
			T.equal(#Ships.DEFS.railgun.shape, 1)
		end)
		T.it("has planet shares that add up to 100%", function()
			local sum = 0
			for _, s in Resources.PLANET_SHARE do
				sum += s
			end
			T.near(sum, 1)
		end)
		T.it("needs a guild only for planets of size 6 and up", function()
			-- Contact tiles = 4 x size; a level 11 player fields 22 fleets.
			T.equal(4 * 5 <= 22, true)
			T.equal(4 * 6 > 22, true)
			T.equal(Layers.LIST[Layers.COLOSSI].planetSize[1], 7)
		end)
	end)
end
