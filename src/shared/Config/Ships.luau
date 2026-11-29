--!strict
-- Ship types. Stats are level 1 values; every stat grows by +10% of its level 1 value per level.
-- Source: GDD "Ships & Combat" and prototype v7 data.gd.
--   shape    tiles at rotation 0, as { x, y } pairs
--   aura     aura reach in tiles from the ship's edge (0 = none); hulls = aura hulls
--   hp, atk  hull HP and damage per second to ships; range in layers
--   patk     damage per second to planets; prange its range in layers
--   shield   shield layer HP (shield ships only)
--   cap      resources this ship can capture per attack
--   cost     { Flux, Struct, Sil, Carb } to craft at level 1 (empty = can't be crafted)
--   upkeep   { Flux, Struct, Sil, Carb } per minute
--   time     level 1 craft time in minutes
--   main     main ships can lead a fleet; secondary ships can't

export type ShipKind = "seed" | "craft" | "warship" | "refinery" | "railgun" | "emp" | "shield" | "bomb"

export type ShipDef = {
	name: string,
	main: boolean,
	shape: { { number } },
	aura: number,
	hulls: number,
	hp: number,
	atk: number,
	range: number,
	patk: number,
	prange: number,
	shield: number,
	cap: number,
	cost: { number },
	upkeep: { number },
	time: number,
	regenPerMin: number,
}

local Ships = {}

Ships.DEFS = {
	seed = {
		name = "Seed Ship",
		main = true,
		shape = {
			{ 1, 1 },
			{ 2, 1 },
			{ 3, 1 },
			{ 1, 2 },
			{ 2, 2 },
			{ 3, 2 },
			{ 1, 3 },
			{ 2, 3 },
			{ 3, 3 },
			{ 0, 0 },
		},
		aura = 3,
		hulls = 2,
		hp = 1000,
		atk = 50,
		range = 1,
		patk = 0,
		prange = 0,
		shield = 0,
		cap = 10000,
		cost = {},
		upkeep = { 0, 0, 0, 0 },
		time = 0,
		regenPerMin = 15,
	},
	craft = {
		name = "Craft Ship",
		main = true,
		shape = {
			{ 0, 0 },
			{ 1, 0 },
			{ 2, 0 },
			{ 0, 1 },
			{ 0, 2 },
			{ 1, 1 },
			{ 2, 1 },
			{ 3, 1 },
			{ 1, 2 },
			{ 1, 3 },
		},
		aura = 0,
		hulls = 0,
		hp = 500,
		atk = 0,
		range = 0,
		patk = 0,
		prange = 0,
		shield = 0,
		cap = 5000,
		cost = { 200, 1000, 500, 500 },
		upkeep = { 10, 10, 0, 0 },
		time = 60,
		regenPerMin = 10,
	},
	warship = {
		name = "Warship",
		main = true,
		shape = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 0, 2 } },
		aura = 2,
		hulls = 1,
		hp = 500,
		atk = 25,
		range = 1,
		patk = 0,
		prange = 0,
		shield = 0,
		cap = 5000,
		cost = { 100, 1000, 200, 50 },
		upkeep = { 10, 0, 0, 10 },
		time = 30,
		regenPerMin = 10,
	},
	refinery = {
		name = "Refinery",
		main = true,
		shape = { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 } },
		aura = 0,
		hulls = 0,
		hp = 200,
		atk = 0,
		range = 0,
		patk = 50,
		prange = 1,
		shield = 0,
		cap = 20000,
		cost = { 300, 500, 200, 1000 },
		upkeep = { 20, 0, 0, 10 },
		time = 30,
		regenPerMin = 10,
	},
	railgun = {
		name = "Railgun",
		main = false,
		shape = { { 0, 0 } },
		aura = 0,
		hulls = 0,
		hp = 100,
		atk = 5,
		range = 3,
		patk = 0,
		prange = 0,
		shield = 0,
		cap = 1000,
		cost = { 20, 300, 100, 100 },
		upkeep = { 1, 0, 0, 10 },
		time = 5,
		regenPerMin = 10,
	},
	emp = {
		name = "EMP",
		main = false,
		shape = { { 0, 0 } },
		aura = 0,
		hulls = 0,
		hp = 100,
		atk = 0,
		range = 1,
		patk = 0,
		prange = 0,
		shield = 0,
		cap = 1000,
		cost = { 10, 200, 200, 200 },
		upkeep = { 1, 0, 0, 10 },
		time = 5,
		regenPerMin = 10,
	},
	shield = {
		name = "Shield",
		main = false,
		shape = { { 0, 0 } },
		aura = 0,
		hulls = 0,
		hp = 100,
		atk = 0,
		range = 1,
		patk = 0,
		prange = 0,
		shield = 200,
		cap = 1000,
		cost = { 10, 200, 500, 0 },
		upkeep = { 1, 0, 20, 0 },
		time = 5,
		regenPerMin = 10,
	},
	bomb = {
		name = "Bombardment",
		main = false,
		shape = { { 0, 0 } },
		aura = 0,
		hulls = 0,
		hp = 100,
		atk = 0,
		range = 2,
		patk = 7,
		prange = 2,
		shield = 0,
		cap = 1000,
		cost = { 20, 200, 200, 250 },
		upkeep = { 1, 0, 0, 20 },
		time = 5,
		regenPerMin = 10,
	},
} :: { [ShipKind]: ShipDef }

Ships.ORDER = { "seed", "craft", "warship", "refinery", "railgun", "emp", "shield", "bomb" } :: { ShipKind }
Ships.SECONDARY = { railgun = true, emp = true, shield = true, bomb = true } :: { [ShipKind]: boolean }

-- What every new player starts with, all level 1.
Ships.START_FLEET =
	{ "seed", "warship", "railgun", "railgun", "bomb", "emp", "emp", "shield", "shield" } :: { ShipKind }

Ships.FLEET_GRID = 12 -- the fleet map is 12 x 12 tiles
Ships.FLEET_MAX_SPACES = 64
Ships.SHIELD_RADIUS = 1 -- shield ships cover ships 1 tile around them
Ships.QUEUE_SLOTS = 3 -- craft queue on the seed ship and every craft ship

return Ships
