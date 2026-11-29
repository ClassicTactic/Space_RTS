--!strict
-- Fleet formations on the 12 x 12 fleet map: ship shapes, checks, and the aura and shield
-- analysis the battle layer uses. Ported from prototype v7 main.gd (_rot_shape, _ship_tiles,
-- _fleet_problem, _fleet_stats). The front of a formation is its highest x.

local Ships = require("../Config/Ships")
local Auras = require("../Config/Auras")
local Types = require("../Types")
local Levels = require("./Levels")

type Ship = Types.Ship
type Fleet = Types.Fleet
type ShipKind = Ships.ShipKind

export type Tile = { x: number, y: number }

export type ShipFlags = {
	inSeedAura: boolean,
	inWarAura: boolean,
	shielded: boolean, -- covered by another shield ship (or is one)
	depth: number, -- layers behind this formation's front line (0 = on the front)
	reachesEnemy: boolean, -- railguns, EMPs and bombardment close enough to the front to matter
	mult: number, -- damage multiplier from Damage and Speed auras
	range: number, -- range in layers, including Special aura bonuses
	atk: number, -- level-scaled damage per second
	damageBonus: number,
	speedMult: number,
	specialLevel: number,
	shieldBonus: number, -- extra shield HP fraction from Special auras
	harassBonus: number, -- extra % output cut per hit from Special auras
	covers: { number }, -- indexes of shield ships covering this ship
}

export type FleetStats = {
	front: number,
	problem: string?,
	flags: { ShipFlags },
	capLimit: number,
}

local Formation = {}

local function key(x: number, y: number): number
	return (x + 100) * 1000 + (y + 100)
end

-- Shape tiles after `rot` quarter turns, shifted so the smallest x and y are 0.
function Formation.rotateShape(shape: { { number } }, rot: number): { Tile }
	local pts: { Tile } = {}
	for _, s in shape do
		local x, y = s[1], s[2]
		for _ = 1, rot % 4 do
			x, y = -y, x
		end
		table.insert(pts, { x = x, y = y })
	end
	local mnx, mny = math.huge, math.huge
	for _, p in pts do
		mnx = math.min(mnx, p.x)
		mny = math.min(mny, p.y)
	end
	for _, p in pts do
		p.x -= mnx
		p.y -= mny
	end
	return pts
end

function Formation.shipTiles(ship: Ship): { Tile }
	local out = Formation.rotateShape(Ships.DEFS[ship.kind].shape, ship.rot)
	for _, p in out do
		p.x += ship.x
		p.y += ship.y
	end
	return out
end

function Formation.spaces(fleet: Fleet): number
	local n = 0
	for _, s in fleet.ships do
		n += #Ships.DEFS[s.kind].shape
	end
	return n
end

function Formation.hasMain(fleet: Fleet): boolean
	for _, s in fleet.ships do
		if Ships.DEFS[s.kind].main then
			return true
		end
	end
	return false
end

function Formation.seedLevelIn(fleet: Fleet): number?
	for _, s in fleet.ships do
		if s.kind == "seed" then
			return s.level
		end
	end
	return nil
end

-- What's wrong with a formation, or nil if it's legal. Ships must sit on the grid, not overlap,
-- and all touch (edges or corners count).
function Formation.problem(fleet: Fleet): string?
	local occ: { [number]: Tile } = {}
	local count = 0
	for _, s in fleet.ships do
		for _, v in Formation.shipTiles(s) do
			if v.x < 0 or v.y < 0 or v.x >= Ships.FLEET_GRID or v.y >= Ships.FLEET_GRID then
				return "A ship is off the grid."
			end
			local k = key(v.x, v.y)
			if occ[k] then
				return "Ships overlap."
			end
			occ[k] = v
			count += 1
		end
	end
	if Formation.spaces(fleet) > Ships.FLEET_MAX_SPACES then
		return "The fleet is over 64 spaces."
	end
	if count == 0 then
		return nil
	end
	local start: Tile? = nil
	for _, v in occ do
		start = v
		break
	end
	local first = start :: Tile
	local seen = { [key(first.x, first.y)] = true }
	local stack = { first }
	local reached = 1
	while #stack > 0 do
		local v = table.remove(stack) :: Tile
		for dx = -1, 1 do
			for dy = -1, 1 do
				local k = key(v.x + dx, v.y + dy)
				local w = occ[k]
				if w and not seen[k] then
					seen[k] = true
					reached += 1
					table.insert(stack, w)
				end
			end
		end
	end
	if reached ~= count then
		return "Formation is broken: every ship must touch the fleet (edges or corners)."
	end
	return nil
end

local function activeHulls(ship: Ship): { Types.Hull }
	local out = {}
	for _, h in ship.hulls or {} do
		if h.level > 0 and h.aura ~= nil then
			table.insert(out, h)
		end
	end
	return out
end

-- Aura coverage, shield cover, depth and damage multipliers for every ship in a fleet.
-- A broken formation fights at half strength, as in the prototype.
function Formation.stats(fleet: Fleet): FleetStats
	local ships = fleet.ships
	local n = #ships
	local tilesOf: { { Tile } } = {}
	local dmg, spd, spec, inSeed, inWar = {}, {}, {}, {}, {}
	for i = 1, n do
		tilesOf[i] = Formation.shipTiles(ships[i])
		dmg[i], spd[i], spec[i], inSeed[i], inWar[i] = 0, 1, 0, false, false
	end

	local shieldZone: { [number]: number } = {}
	for i = 1, n do
		local s = ships[i]
		local def = Ships.DEFS[s.kind]
		if s.kind == "shield" then
			local r = Ships.SHIELD_RADIUS
			for _, v in tilesOf[i] do
				for dx = -r, r do
					for dy = -r, r do
						shieldZone[key(v.x + dx, v.y + dy)] = i
					end
				end
			end
		end
		local hulls = activeHulls(s)
		local zr = def.aura
		if #hulls > 0 and zr > 0 then
			local zone: { [number]: boolean } = {}
			for _, v in tilesOf[i] do
				for dx = -zr, zr do
					for dy = -zr, zr do
						zone[key(v.x + dx, v.y + dy)] = true
					end
				end
			end
			for j = 1, n do
				if j ~= i then
					local inside = false
					for _, v in tilesOf[j] do
						if zone[key(v.x, v.y)] then
							inside = true
							break
						end
					end
					if inside then
						if s.kind == "seed" then
							inSeed[j] = true
						else
							inWar[j] = true
						end
						for _, h in hulls do
							if h.aura == "damage" then
								dmg[j] += Auras.DAMAGE_PER_LEVEL * h.level
							elseif h.aura == "speed" then
								spd[j] *= (1 / Auras.SPEED_PER_LEVEL) ^ h.level
							elseif h.aura == "special" and not Ships.DEFS[ships[j].kind].main then
								spec[j] += h.level
							end
						end
					end
				end
			end
		end
	end

	local problem = Formation.problem(fleet)
	local penalty = if problem then 0.5 else 1
	local front = -math.huge
	for i = 1, n do
		for _, v in tilesOf[i] do
			front = math.max(front, v.x)
		end
	end

	local flags: { ShipFlags } = {}
	local cap = 0
	for i = 1, n do
		local s = ships[i]
		local def = Ships.DEFS[s.kind]
		local shielded = s.kind == "shield"
		local covers: { number } = {}
		local depth = math.huge
		for _, v in tilesOf[i] do
			local z = shieldZone[key(v.x, v.y)]
			if z and z ~= i then
				shielded = true
				if not table.find(covers, z) then
					table.insert(covers, z)
				end
			end
			depth = math.min(depth, front - v.x)
		end
		local range = def.range
		if s.kind == "railgun" then
			range += math.floor(math.min(spec[i], 9) / 3)
		elseif s.kind == "emp" then
			range += math.floor(spec[i] / 2)
		end
		local reaches = true
		if s.kind == "railgun" or s.kind == "emp" then
			reaches = depth <= range - 1
		elseif s.kind == "bomb" then
			reaches = depth <= def.prange - 1
		end
		cap += Levels.stat(s.kind, s.level, "cap")
		flags[i] = {
			inSeedAura = inSeed[i],
			inWarAura = inWar[i],
			shielded = shielded,
			depth = depth,
			reachesEnemy = reaches,
			mult = penalty * (1 + dmg[i]) * spd[i],
			range = range,
			atk = Levels.stat(s.kind, s.level, "atk"),
			damageBonus = dmg[i],
			speedMult = spd[i],
			specialLevel = spec[i],
			shieldBonus = if s.kind == "shield" then Auras.SPECIAL_SHIELD_PER_LEVEL * spec[i] else 0,
			harassBonus = if s.kind == "bomb" then Auras.SPECIAL_BOMB_PER_LEVEL * spec[i] else 0,
			covers = covers,
		}
	end
	return { front = front, problem = problem, flags = flags, capLimit = cap }
end

-- Finds a legal spot for `ship` in `fleet` (which must not contain it yet) and sets its x, y
-- and rot. Secondary ships go as far forward as they can, main ships as far back, which
-- matches the AUTO spots in the prototype. Returns false when nothing fits.
function Formation.autoPlace(fleet: Fleet, ship: Ship): boolean
	if Formation.spaces(fleet) + #Ships.DEFS[ship.kind].shape > Ships.FLEET_MAX_SPACES then
		return false
	end
	local grid = Ships.FLEET_GRID
	local forward = not Ships.DEFS[ship.kind].main
	local trial: Fleet = { id = fleet.id, ships = table.clone(fleet.ships) }
	table.insert(trial.ships, ship)
	-- Rows from the middle outward, so formations grow evenly.
	local rows = {}
	local mid = (grid - 1) / 2
	for y = 0, grid - 1 do
		table.insert(rows, y)
	end
	table.sort(rows, function(a, b)
		return math.abs(a - mid) < math.abs(b - mid)
	end)
	-- Secondary ships fill the current front column first and only push the front out when
	-- nothing else fits; main ships fill from the back.
	local front, back = -1, grid
	for _, other in fleet.ships do
		for _, v in Formation.shipTiles(other) do
			front = math.max(front, v.x)
			back = math.min(back, v.x)
		end
	end
	local columns = {}
	if front < 0 then
		local start = if forward then grid // 2 else 0
		for x = start, grid - 1 do
			table.insert(columns, x)
		end
		for x = start - 1, 0, -1 do
			table.insert(columns, x)
		end
	elseif forward then
		for x = front, 0, -1 do
			table.insert(columns, x)
		end
		for x = front + 1, grid - 1 do
			table.insert(columns, x)
		end
	else
		for x = 0, grid - 1 do
			table.insert(columns, x)
		end
	end
	for _, x in columns do
		for _, y in rows do
			for rot = 0, 3 do
				ship.x, ship.y, ship.rot = x, y, rot
				if Formation.problem(trial) == nil then
					return true
				end
			end
		end
	end
	return false
end

-- Max hull HP, including the seed ship's fleet health bonus when the seed ship is in this fleet.
function Formation.maxHp(ship: Ship, fleet: Fleet?): number
	local hp = Levels.stat(ship.kind, ship.level, "hp")
	if fleet then
		local seedLevel = Formation.seedLevelIn(fleet)
		if seedLevel then
			hp *= 1 + Levels.seedFleetHpBonus(seedLevel)
		end
	end
	return hp
end

-- Max shield layer HP for a shield ship, including Special aura bonuses.
function Formation.maxShield(ship: Ship, flags: ShipFlags?): number
	local bonus = if flags then flags.shieldBonus else 0
	return Levels.stat(ship.kind, ship.level, "shield") * (1 + bonus)
end

-- Damage per second the fleet deals to ships `layers` away (a power rating).
function Formation.damageAt(stats: FleetStats, layers: number): number
	local total = 0
	for _, f in stats.flags do
		if f.reachesEnemy and f.atk > 0 and f.range >= layers then
			total += f.atk * f.mult
		end
	end
	return total
end

return Formation
