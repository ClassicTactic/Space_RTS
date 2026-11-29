--!strict
-- Tile paths for fleets. A fleet moves one tile every World.SECONDS_PER_TILE seconds, in any
-- of the 8 directions, around planets and anything else `blocked` reports.
-- A move is stored as its path and start time; where the fleet is now is worked out from the
-- clock, so no server has to tick fleets along.

local World = require("../Config/World")
local Grid = require("./Grid")

export type Step = { number } -- { x, y }

export type Move = {
	path: { Step }, -- tiles after the start tile, in order
	from: Step,
	startedAt: number,
}

local Path = {}

Path.MAX_SEARCH = 60000 -- tiles A* may look at before giving up (folding covers long trips)

-- Binary heap of { f, key } for A*.
local function push(heap: { { number } }, f: number, k: number)
	table.insert(heap, { f, k })
	local i = #heap
	while i > 1 do
		local p = i // 2
		if heap[p][1] <= heap[i][1] then
			break
		end
		heap[p], heap[i] = heap[i], heap[p]
		i = p
	end
end

local function pop(heap: { { number } }): { number }?
	local n = #heap
	if n == 0 then
		return nil
	end
	local top = heap[1]
	heap[1] = heap[n]
	heap[n] = nil
	n -= 1
	local i = 1
	while true do
		local l, r = i * 2, i * 2 + 1
		local s = i
		if l <= n and heap[l][1] < heap[s][1] then
			s = l
		end
		if r <= n and heap[r][1] < heap[s][1] then
			s = r
		end
		if s == i then
			break
		end
		heap[s], heap[i] = heap[i], heap[s]
		i = s
	end
	return top
end

-- Finds the shortest 8-way path from (sx, sy) to (tx, ty). The goal itself must not be blocked.
-- Returns the tiles after the start, or nil if there's no path within MAX_SEARCH tiles.
function Path.find(
	sx: number,
	sy: number,
	tx: number,
	ty: number,
	blocked: (x: number, y: number) -> boolean
): { Step }?
	if sx == tx and sy == ty then
		return {}
	end
	if blocked(tx, ty) then
		return nil
	end
	local startK = Grid.key(sx, sy)
	local goalK = Grid.key(tx, ty)
	local g: { [number]: number } = { [startK] = 0 }
	local came: { [number]: number } = {}
	local closed: { [number]: boolean } = {}
	local heap: { { number } } = {}
	push(heap, Grid.dist(sx, sy, tx, ty), startK)
	local seen = 0
	while true do
		local top = pop(heap)
		if not top then
			return nil
		end
		local k = top[2]
		if k == goalK then
			break
		end
		if not closed[k] then
			closed[k] = true
			seen += 1
			if seen > Path.MAX_SEARCH then
				return nil
			end
			local x, y = Grid.unkey(k)
			local gk = g[k]
			for _, d in Grid.ALL do
				local nx, ny = x + d[1], y + d[2]
				local nk = Grid.key(nx, ny)
				if not closed[nk] and Grid.inside(nx, ny) and not blocked(nx, ny) then
					-- Diagonals may not cut between two solid tiles.
					local cut = d[1] ~= 0 and d[2] ~= 0 and blocked(x + d[1], y) and blocked(x, y + d[2])
					if not cut then
						-- A tiny extra cost on diagonals keeps paths straight where it's free.
						local ng = gk + (if d[1] ~= 0 and d[2] ~= 0 then 1.001 else 1)
						if g[nk] == nil or ng < g[nk] then
							g[nk] = ng
							came[nk] = k
							push(heap, ng + Grid.dist(nx, ny, tx, ty), nk)
						end
					end
				end
			end
		end
	end
	local out: { Step } = {}
	local k = goalK
	while k ~= startK do
		local x, y = Grid.unkey(k)
		table.insert(out, 1, { x, y })
		k = came[k]
	end
	return out
end

-- How many steps of the move are done at `now`.
function Path.stepsDone(m: Move, now: number): number
	local n = math.floor((now - m.startedAt) / World.SECONDS_PER_TILE)
	return math.clamp(n, 0, #m.path)
end

-- The tile a moving fleet is on at `now`.
function Path.tileAt(m: Move, now: number): Step
	local n = Path.stepsDone(m, now)
	if n == 0 then
		return m.from
	end
	return m.path[n]
end

function Path.arrivesAt(m: Move): number
	return m.startedAt + #m.path * World.SECONDS_PER_TILE
end

function Path.isDone(m: Move, now: number): boolean
	return now >= Path.arrivesAt(m)
end

return Path
