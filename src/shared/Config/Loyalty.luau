--!strict
-- Loyalty rewards: free shields and speed-ups for coming back. Source: GDD "Monetization"
-- (loyal players earn free shields and speed-ups). The schedule is a proposal to tune.
--
-- One claim per day (UTC). Claiming on consecutive days climbs the 7-day ladder; missing a
-- day starts it again. After day 7 the ladder repeats from day 1, but every full week in a
-- row also adds a bonus 24-hour shield.

local Loyalty = {}

-- [day] = list of { kind, minutes, count }
Loyalty.LADDER = {
	{ { "speedup", 5, 2 } },
	{ { "speedup", 15, 2 } },
	{ { "speedup", 30, 2 } },
	{ { "speedup", 60, 1 }, { "shield", 180, 1 } },
	{ { "speedup", 180, 1 } },
	{ { "speedup", 480, 1 } },
	{ { "speedup", 720, 1 }, { "shield", 480, 1 } },
}

Loyalty.WEEK_BONUS = { "shield", 1440, 1 }

return Loyalty
