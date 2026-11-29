--!strict
-- Daily loyalty claims (see Config/Loyalty).

local Config = require("../Config/Loyalty")

local Loyalty = {}

export type State = { lastDay: number, streak: number }

-- Whole UTC days since 1970 for a time in seconds.
function Loyalty.dayOf(t: number): number
	return math.floor(t / 86400)
end

-- Whether a claim is ready, and the streak it would give.
function Loyalty.next(s: State?, now: number): (boolean, number)
	local today = Loyalty.dayOf(now)
	local last = if s then s.lastDay else -1
	local streak = if s then s.streak else 0
	if last == today then
		return false, streak
	end
	if last == today - 1 then
		return true, streak + 1
	end
	return true, 1
end

-- The rewards for a streak day: the ladder step, plus the weekly bonus every 7th day.
function Loyalty.rewards(streak: number): { { any } }
	local ladder = Config.LADDER
	local day = (streak - 1) % #ladder + 1
	local out = table.clone(ladder[day])
	if streak % #ladder == 0 then
		table.insert(out, Config.WEEK_BONUS)
	end
	return out
end

-- Seconds until the next claim opens (start of the next UTC day).
function Loyalty.untilNext(now: number): number
	return (Loyalty.dayOf(now) + 1) * 86400 - now
end

return Loyalty
