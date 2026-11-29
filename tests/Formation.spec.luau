--!strict
local Formation = require("../src/shared/Rules/Formation")

local function ship(id: string, kind: any, x: number, y: number, extra: { [string]: any }?): any
	local s: { [string]: any } = { id = id, kind = kind, level = 1, hp = 100, x = x, y = y, rot = 0 }
	for k, v in extra or {} do
		s[k] = v
	end
	return s
end

return function(T)
	T.describe("Formation", function()
		T.it("rotates shapes a quarter turn and shifts them back onto the grid", function()
			local pts = Formation.rotateShape({ { 0, 0 }, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 0, 2 } }, 1)
			local got = {}
			for _, p in pts do
				table.insert(got, `{p.x},{p.y}`)
			end
			T.list(got, { "2,0", "2,1", "2,2", "1,0", "0,0" })
		end)
		T.it("accepts ships that touch at a corner", function()
			local f = { id = "f", ships = { ship("a", "railgun", 0, 0), ship("b", "railgun", 1, 1) } }
			T.equal(Formation.problem(f), nil)
		end)
		T.it("rejects overlaps, gaps and ships off the grid", function()
			T.equal(
				Formation.problem({ id = "f", ships = { ship("a", "railgun", 0, 0), ship("b", "emp", 0, 0) } }),
				"Ships overlap."
			)
			T.equal(
				Formation.problem({ id = "f", ships = { ship("a", "railgun", 0, 0), ship("b", "emp", 5, 5) } }),
				"Formation is broken: every ship must touch the fleet (edges or corners)."
			)
			T.equal(
				Formation.problem({ id = "f", ships = { ship("a", "railgun", 12, 0) } }),
				"A ship is off the grid."
			)
		end)
		T.it("measures depth from the front line (highest x)", function()
			local f =
				{ id = "f", ships = { ship("w", "warship", 0, 0, { hp = 500 }), ship("r", "railgun", 3, 0) } }
			local st = Formation.stats(f)
			T.equal(st.front, 3)
			T.equal(st.flags[1].depth, 1)
			T.equal(st.flags[2].depth, 0)
		end)
		T.it("applies a Damage aura only to ships inside its reach", function()
			local hull = { { aura = "damage", level = 2 } }
			local f = {
				id = "f",
				ships = {
					ship("w", "warship", 0, 0, { hp = 500, hulls = hull }),
					ship("r1", "railgun", 3, 0),
					ship("r2", "railgun", 4, 0),
					ship("r3", "railgun", 5, 0),
				},
			}
			local st = Formation.stats(f)
			T.near(st.flags[2].mult, 1.1)
			T.near(st.flags[3].mult, 1.1)
			T.near(st.flags[4].mult, 1) -- 3 tiles from the warship's edge, outside its 2-tile reach
			T.equal(st.flags[2].inWarAura, true)
		end)
		T.it("gives no aura from an unleveled hull", function()
			local f = {
				id = "f",
				ships = {
					ship("w", "warship", 0, 0, { hulls = { { aura = "damage", level = 0 } } }),
					ship("r", "railgun", 3, 0),
				},
			}
			T.near(Formation.stats(f).flags[2].mult, 1)
		end)
		T.it("multiplies Speed auras: time between shots x0.8 per level", function()
			local f = {
				id = "f",
				ships = {
					ship("w", "warship", 0, 0, { hulls = { { aura = "speed", level = 2 } } }),
					ship("r", "railgun", 3, 0),
				},
			}
			T.near(Formation.stats(f).flags[2].mult, 1 / 0.64)
		end)
		T.it("adds railgun range from Special auras at levels 3, 6 and 9", function()
			local f = {
				id = "f",
				ships = {
					ship("s", "seed", 0, 0, { hulls = { { aura = "special", level = 6 } } }),
					ship("r", "railgun", 4, 1),
				},
			}
			T.equal(Formation.stats(f).flags[2].range, 5)
		end)
		T.it("marks ships next to a shield ship as covered", function()
			local f = {
				id = "f",
				ships = { ship("s", "shield", 5, 5), ship("r", "railgun", 6, 5), ship("e", "emp", 7, 5) },
			}
			local st = Formation.stats(f)
			T.equal(st.flags[2].shielded, true)
			T.list(st.flags[2].covers, { 1 })
			T.equal(st.flags[3].shielded, false)
		end)
		T.it("halves damage for a broken formation", function()
			local f = { id = "f", ships = { ship("a", "railgun", 0, 0), ship("b", "railgun", 5, 5) } }
			T.near(Formation.stats(f).flags[1].mult, 0.5)
		end)
		T.it("adds the seed ship's health bonus to its own fleet", function()
			local seed = ship("s", "seed", 0, 0, { level = 4, hp = 1300 })
			local r = ship("r", "railgun", 4, 1)
			T.near(Formation.maxHp(r, { id = "f", ships = { seed, r } }), 109)
			T.near(Formation.maxHp(r, { id = "f", ships = { r } }), 100)
		end)
	end)
end
