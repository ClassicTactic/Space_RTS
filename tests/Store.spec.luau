--!strict
local Loyalty = require("../src/shared/Rules/Loyalty")
local LoyaltyConfig = require("../src/shared/Config/Loyalty")
local Store = require("../src/shared/Config/Store")
local Loot = require("../src/shared/Config/Loot")
local Profile = require("../src/shared/Rules/Profile")

return function(T)
	T.describe("Loyalty", function()
		local day = 86400
		T.it("claims once a day and builds a streak", function()
			local ok, streak = Loyalty.next(nil, 10 * day + 5)
			T.truthy(ok)
			T.equal(streak, 1)
			ok, streak = Loyalty.next({ lastDay = 10, streak = 1 }, 10 * day + 80000)
			T.truthy(not ok)
			ok, streak = Loyalty.next({ lastDay = 10, streak = 1 }, 11 * day + 1)
			T.truthy(ok)
			T.equal(streak, 2)
			ok, streak = Loyalty.next({ lastDay = 10, streak = 5 }, 12 * day + 1)
			T.equal(streak, 1)
		end)
		T.it("climbs the ladder and adds a weekly bonus", function()
			T.equal(#Loyalty.rewards(1), #LoyaltyConfig.LADDER[1])
			local week = Loyalty.rewards(7)
			T.equal(week[#week], LoyaltyConfig.WEEK_BONUS)
			T.equal(#Loyalty.rewards(8), #LoyaltyConfig.LADDER[1])
			T.equal(Loyalty.untilNext(10 * day + 100), day - 100)
		end)
		T.it("only gives item sizes the game knows", function()
			local known = {}
			for _, m in Loot.SPEEDUP_TIERS do
				known[`speedup{m}`] = true
			end
			for _, m in Loot.SHIELD_TIERS do
				known[`shield{m}`] = true
			end
			for d = 1, 14 do
				for _, r in Loyalty.rewards(d) do
					T.truthy(known[`{r[1]}{r[2]}`], `day {d}: {r[1]} {r[2]}`)
				end
			end
		end)
	end)
	T.describe("Profile.nextDoneAt", function()
		T.it("finds the earliest finishing job", function()
			local p = Profile.new(1, "A", 1000)
			T.equal(Profile.nextDoneAt(p), nil)
			p.resources = { 1e7, 1e7, 1e7, 1e7 }
			local seed = Profile.seed(p) :: any
			T.equal(Profile.craft(p, seed.id, "railgun", 1000), nil)
			local q = p.queues[seed.id]
			T.equal(Profile.nextDoneAt(p), 1000 + q.items[1].duration)
		end)
	end)
	T.describe("Store", function()
		T.it("has unique keys and known item sizes", function()
			local seen = {}
			for _, p in Store.PRODUCTS do
				T.truthy(not seen[p.key], p.key)
				seen[p.key] = true
				if p.kind == "shield" then
					T.truthy(table.find(Loot.SHIELD_TIERS, p.minutes), p.key)
				elseif p.kind == "speedup" then
					T.truthy(table.find(Loot.SPEEDUP_TIERS, p.minutes), p.key)
				else
					T.equal(#(p.amounts :: { number }), 4)
				end
				T.truthy(p.robux > 0)
			end
			T.equal(Store.byKey("shield_180") ~= nil, true)
			T.equal(Store.byProductId(0), nil)
		end)
	end)
end
