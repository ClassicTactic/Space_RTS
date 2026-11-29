--!strict
-- A small seeded random source (Park-Miller). Roblox's Random and Lune differ, so the map
-- generator uses this to give the same galaxy from the same seed everywhere.

export type Rng = {
	state: number,
}

local Rng = {}

local MOD = 2147483647
local MUL = 48271

function Rng.new(seed: number): Rng
	local s = math.floor(math.abs(seed)) % MOD
	if s == 0 then
		s = 1
	end
	return { state = s }
end

-- A number in [0, 1).
function Rng.next(r: Rng): number
	r.state = (r.state * MUL) % MOD
	return (r.state - 1) / (MOD - 1)
end

-- A whole number from lo to hi, inclusive.
function Rng.int(r: Rng, lo: number, hi: number): number
	return lo + math.floor(Rng.next(r) * (hi - lo + 1))
end

-- A real number from lo to hi.
function Rng.range(r: Rng, lo: number, hi: number): number
	return lo + Rng.next(r) * (hi - lo)
end

-- Picks an index from a list of weights that sum to about 1.
function Rng.weighted(r: Rng, weights: { number }): number
	local roll = Rng.next(r)
	local acc = 0
	for i, w in weights do
		acc += w
		if roll < acc then
			return i
		end
	end
	return #weights
end

return Rng
