--!strict
-- Balancing report: how long the main progression takes at typical income, using the real
-- formulas. Run with:  lune run tools/balance
-- It prints, for each seed ship level, the upgrade cost and time, and how many hours of
-- income that cost is for a player holding a typical set of planets for that stage.

local Levels = require("../src/shared/Rules/Levels")
local Layers = require("../src/shared/Config/Layers")
local Resources = require("../src/shared/Config/Resources")
local Progression = require("../src/shared/Config/Progression")

-- Typical income per minute: the average outer rim planet, times the layer multiplier for
-- the layer a player of that seed level usually holds, times planets held (assumption:
-- 1 planet per seed level, layer climbing every 2 levels).
local function rimAverage(): { number }
	local total = { 0, 0, 0, 0 }
	for spec, ranges in Resources.RIM_OUTPUT do
		for r = 1, 4 do
			total[r] += (ranges[r][1] + ranges[r][2]) / 2 * Resources.PLANET_SHARE[spec]
		end
	end
	return total
end

local avg = rimAverage()
local function incomeAt(level: number): { number }
	local layer = math.min(1 + (level - 1) // 2, #Layers.LIST)
	local mult = Layers.LIST[layer].outputMult or 1
	local out = {}
	for r = 1, 4 do
		out[r] = avg[r] * mult * level
	end
	return out, layer
end

local function short(n: number): string
	if n >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif n >= 1e3 then
		return string.format("%.0fk", n / 1e3)
	end
	return string.format("%.0f", n)
end

print("Seed ship upgrades (cost into the level, time, and hours of income it takes)")
print("level | Flux     Struct   Sil      Carb     | build time | income hours (worst resource)")
for level = 2, Progression.SEED_MAX_LEVEL do
	local cost = Levels.seedUpgradeCost(level)
	local minutes = Levels.seedUpgradeTime(level)
	local income = incomeAt(level - 1)
	local worst = 0
	for r = 1, 4 do
		if income[r] > 0 then
			worst = math.max(worst, cost[r] / income[r] / 60)
		end
	end
	print(
		string.format(
			"%5d | %-8s %-8s %-8s %-8s | %8.1f d | %8.1f h",
			level,
			short(cost[1]),
			short(cost[2]),
			short(cost[3]),
			short(cost[4]),
			minutes / 1440,
			worst
		)
	)
end

print("\nWarship crafted at each level (cost and time)")
for level = 1, Progression.SEED_MAX_LEVEL do
	local c = Levels.craftCost("warship", level)
	print(
		string.format(
			"%5d | %s total | %.1f h",
			level,
			short(c[1] + c[2] + c[3] + c[4]),
			Levels.craftTime("warship", level) / 60
		)
	)
end
