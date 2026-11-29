--!strict
-- Timers are never ticked. Each stores when it started and how long it runs, so any server
-- can tell how far along it is from the current time alone, even after the player was offline.

local Timers = {}

export type Timer = {
	startedAt: number,
	duration: number,
}

function Timers.new(now: number, duration: number): Timer
	return { startedAt = now, duration = duration }
end

function Timers.endsAt(t: Timer): number
	return t.startedAt + t.duration
end

function Timers.remaining(t: Timer, now: number): number
	return math.max(0, Timers.endsAt(t) - now)
end

function Timers.isDone(t: Timer, now: number): boolean
	return now >= Timers.endsAt(t)
end

-- 0 to 1.
function Timers.progress(t: Timer, now: number): number
	if t.duration <= 0 then
		return 1
	end
	return math.clamp((now - t.startedAt) / t.duration, 0, 1)
end

-- A speed-up takes time off the end of the timer.
function Timers.speedUp(t: Timer, seconds: number): Timer
	return { startedAt = t.startedAt, duration = math.max(0, t.duration - seconds) }
end

-- Charges that refill one at a time (fold charges). Stored as the time the next charge
-- started filling plus how many were full then.
export type Charges = {
	full: number,
	fillingSince: number,
}

function Timers.chargesNow(c: Charges, now: number, max: number, perCharge: number): (number, number?)
	if c.full >= max then
		return max, nil
	end
	local gained = math.floor((now - c.fillingSince) / perCharge)
	local full = math.min(max, c.full + gained)
	if full >= max then
		return max, nil
	end
	local nextAt = c.fillingSince + (gained + 1) * perCharge
	return full, nextAt
end

-- Spends one charge, returning the new stored state, or nil if none are full.
function Timers.spendCharge(c: Charges, now: number, max: number, perCharge: number): Charges?
	local full, nextAt = Timers.chargesNow(c, now, max, perCharge)
	if full <= 0 then
		return nil
	end
	if full >= max then
		-- A full stack starts refilling from now.
		return { full = full - 1, fillingSince = now }
	end
	-- Keep progress on the charge that is already filling.
	return { full = full - 1, fillingSince = (nextAt :: number) - perCharge }
end

return Timers
