--!strict
-- Planet output, upkeep and settling a player's resources over a stretch of time.
-- Ported from prototype v7 main.gd (_yields, _upkeep_total, _update_economy, _upkeep_loss).
-- Rates are per minute; time is in seconds.

local Resources = require("../Config/Resources")
local Combat = require("../Config/Combat")
local Ships = require("../Config/Ships")
local Levels = require("./Levels")

type ShipKind = Ships.ShipKind

local Economy = {}

-- Rolls a planet's output per minute. `randRange(min, max)` returns a number in that range,
-- so the server can pass its own seeded random source.
function Economy.rollOutput(
	specialty: number,
	layerMult: number,
	randRange: (number, number) -> number
): { number }
	local spec = Resources.RIM_OUTPUT[specialty]
	local out = {}
	for r = 1, 4 do
		local v = randRange(spec[r][1], spec[r][2]) * layerMult
		out[r] = math.floor(v + 0.5)
	end
	return out
end

-- Output after bombardment cuts (harass is a percentage, 0 to 20).
function Economy.yields(output: { number }, harass: number): { number }
	local out = {}
	for r = 1, 4 do
		out[r] = output[r] * (1 - harass / 100)
	end
	return out
end

export type UpkeepShip = {
	id: string,
	kind: ShipKind,
	level: number,
}

function Economy.upkeepTotal(ships: { UpkeepShip }): { number }
	local out = { 0, 0, 0, 0 }
	for _, s in ships do
		local u = Levels.upkeep(s.kind, s.level)
		for i = 1, 4 do
			out[i] += u[i]
		end
	end
	return out
end

-- The cheapest ship that pays upkeep in this resource (never the seed ship), or nil.
function Economy.cheapestPaying(ships: { UpkeepShip }, resource: number): number?
	local best: number? = nil
	local bestValue = math.huge
	for i, s in ships do
		if s.kind ~= "seed" and Levels.upkeep(s.kind, s.level)[resource] > 0 then
			local v = Levels.craftedValue(s.kind, s.level)
			if v < bestValue then
				bestValue = v
				best = i
			end
		end
	end
	return best
end

export type SettleResult = {
	resources: { number },
	ships: { UpkeepShip }, -- the ships still alive
	lost: { UpkeepShip }, -- destroyed because upkeep couldn't be paid, in order
}

-- Works out resources after `seconds` of income and upkeep, all at once. Used when a player
-- comes back online and whenever their numbers change. When a resource runs out while upkeep
-- still drains it, the cheapest ship paying it is destroyed every 3 seconds until it balances.
function Economy.settle(
	resources: { number },
	incomePerMin: { number },
	ships: { UpkeepShip },
	seconds: number,
	upkeepPaused: boolean
): SettleResult
	local res = table.clone(resources)
	local alive = table.clone(ships)
	local lost: { UpkeepShip } = {}
	local remaining = seconds

	local function rates(): { number }
		local net = table.clone(incomePerMin)
		if not upkeepPaused then
			local up = Economy.upkeepTotal(alive)
			for i = 1, 4 do
				net[i] -= up[i]
			end
		end
		return net
	end

	local function advance(dt: number, net: { number })
		for i = 1, 4 do
			res[i] = math.max(0, res[i] + net[i] / 60 * dt)
		end
		remaining -= dt
	end

	local guard = 0
	while remaining > 0 and guard < 10000 do
		guard += 1
		local net = rates()
		-- Is any resource already empty and still draining?
		local failing: number? = nil
		for i = 1, 4 do
			if res[i] <= 0 and net[i] < 0 then
				failing = i
				break
			end
		end
		if failing then
			if remaining < Combat.UPKEEP_FAIL_EVERY then
				advance(remaining, net)
				break
			end
			advance(Combat.UPKEEP_FAIL_EVERY, net)
			local idx = Economy.cheapestPaying(alive, failing)
			if idx == nil then
				-- Nothing left to lose for this resource; the rest of the time passes normally.
				advance(remaining, net)
				break
			end
			table.insert(lost, table.remove(alive, idx) :: UpkeepShip)
		else
			-- Time until the first resource runs dry.
			local untilEmpty = math.huge
			local emptying = 0
			for i = 1, 4 do
				if net[i] < 0 and res[i] > 0 then
					local t = res[i] / -net[i] * 60
					if t < untilEmpty then
						untilEmpty = t
						emptying = i
					end
				end
			end
			if untilEmpty >= remaining then
				advance(remaining, net)
				break
			end
			advance(untilEmpty, net)
			res[emptying] = 0
		end
	end
	return { resources = res, ships = alive, lost = lost }
end

-- Resources left after a seed ship defeat: anything above the floor is lost.
function Economy.defeatFloor(resources: { number }): { number }
	local out = {}
	for i = 1, 4 do
		out[i] = math.min(resources[i], Resources.DEFEAT_FLOOR[i])
	end
	return out
end

return Economy
