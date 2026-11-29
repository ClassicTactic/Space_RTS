--!strict
local Battle = require("../src/shared/Rules/Battle")

local function ship(id: string, kind: any, x: number, y: number, extra: { [string]: any }?): any
	local s: { [string]: any } = { id = id, kind = kind, level = 1, hp = 100, x = x, y = y, rot = 0 }
	for k, v in extra or {} do
		s[k] = v
	end
	return s
end

local function fleet(id: string, ships: { any }): any
	return { id = id, ships = ships }
end

return function(T)
	T.describe("Battle", function()
		T.it("two railguns beat one in 10 rounds", function()
			local a = fleet("a", { ship("a1", "railgun", 0, 0), ship("a2", "railgun", 0, 1) })
			local b = fleet("b", { ship("b1", "railgun", 0, 0) })
			local r = Battle.simulate({ a }, { b }, 0)
			T.equal(r.rounds, 10)
			T.equal(r.winner, "a")
			T.near(r.a.dealt, 100)
			T.near(r.b.dealt, 50)
			T.near(r.a.fleets[1].ships[1].hp, 50)
			T.near(r.a.fleets[1].ships[2].hp, 100)
		end)
		T.it("never changes the fleets it was given", function()
			local a = fleet("a", { ship("a1", "railgun", 0, 0) })
			local b = fleet("b", { ship("b1", "railgun", 0, 0) })
			Battle.simulate({ a }, { b }, 0)
			T.equal(a.ships[1].hp, 100)
			T.equal(b.ships[1].hp, 100)
		end)
		T.it("EMPs self-destruct to kill a shield ship through its shield", function()
			local a = fleet("a", { ship("e", "emp", 0, 0) })
			local b = fleet("b", { ship("s", "shield", 0, 0, { sp = 200 }) })
			local r = Battle.simulate({ a }, { b }, 0)
			T.equal(r.rounds, 1)
			T.equal(r.a.empsFired, 1)
			T.equal(r.b.fleets[1].ships[1].hp, 0)
			T.equal(r.winner, nil)
		end)
		T.it("EMPs switch off bombardment for a minute", function()
			local a = fleet("a", { ship("e", "emp", 0, 0) })
			local b = fleet("b", { ship("bm", "bomb", 0, 0) })
			local r = Battle.simulate({ a }, { b }, 500)
			T.equal(r.a.bombsDisabled, 1)
			T.equal(r.b.fleets[1].bombOffUntil, 560)
			T.equal(r.b.fleets[1].ships[1].hp, 100)
		end)
		T.it("shield ships soak hits aimed at the ships they cover", function()
			-- b's railgun sits on the front with a shield ship right behind it.
			local a = fleet("a", { ship("a1", "railgun", 0, 0) })
			local b = fleet("b", { ship("s", "shield", 0, 0, { sp = 200 }), ship("b1", "railgun", 1, 0) })
			local r = Battle.simulate({ a }, { b }, 0)
			T.equal(r.rounds, 20)
			T.equal(r.winner, "b")
			T.near(r.b.fleets[1].ships[2].hp, 100)
			T.near(r.b.fleets[1].ships[1].sp :: number, 100)
		end)
		T.it("reports a seed ship defeat", function()
			local a = fleet("a", { ship("w", "warship", 0, 0, { hp = 500, level = 11 }) })
			local b = fleet("b", { ship("s", "seed", 0, 0, { hp = 10 }) })
			local r = Battle.simulate({ a }, { b }, 0)
			T.equal(r.b.seedDefeated, true)
			T.equal(r.winner, "a")
		end)
		T.it("lets several fleets gang up on one", function()
			local a1 = fleet("a1", { ship("x", "railgun", 0, 0) })
			local a2 = fleet("a2", { ship("y", "railgun", 0, 0) })
			local b = fleet("b", { ship("b1", "railgun", 0, 0) })
			local r = Battle.simulate({ a1, a2 }, { b }, 0)
			T.equal(r.rounds, 10)
			T.equal(r.winner, "a")
		end)
	end)
end
