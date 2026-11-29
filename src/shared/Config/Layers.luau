--!strict
-- Galaxy layers from the outside in. Index 1 is the starting band, index 7 the colossi.
-- Tile bands are for a 1,000-player galaxy (580 x 580 tiles, black hole at the centre),
-- from the map design board. Output and HP multipliers come from the GDD.

export type Layer = {
	name: string,
	innerTiles: number, -- distance from the centre where the band starts (Chebyshev tiles)
	outerTiles: number,
	outputMult: number,
	planetHp: number,
	planetSize: { number }, -- { min, max } block size in tiles
	targetPlanets: number,
	raiderLevel: number,
}

local Layers = {}

Layers.LIST = {
	{
		name = "Starting band",
		innerTiles = 265,
		outerTiles = 290,
		outputMult = 1,
		planetHp = 1000,
		planetSize = { 1, 1 },
		targetPlanets = 1000,
		raiderLevel = 1,
	},
	{
		name = "Outer rim",
		innerTiles = 200,
		outerTiles = 265,
		outputMult = 1,
		planetHp = 1000,
		planetSize = { 1, 2 },
		targetPlanets = 730,
		raiderLevel = 1,
	},
	{
		name = "Outer reach",
		innerTiles = 150,
		outerTiles = 200,
		outputMult = 1.5,
		planetHp = 1500,
		planetSize = { 2, 3 },
		targetPlanets = 470,
		raiderLevel = 1,
	},
	{
		name = "Mid belt",
		innerTiles = 100,
		outerTiles = 150,
		outputMult = 2,
		planetHp = 2000,
		planetSize = { 3, 4 },
		targetPlanets = 330,
		raiderLevel = 2,
	},
	{
		name = "Inner ring",
		innerTiles = 60,
		outerTiles = 100,
		outputMult = 3,
		planetHp = 3000,
		planetSize = { 4, 5 },
		targetPlanets = 200,
		raiderLevel = 3,
	},
	{
		name = "Core shell",
		innerTiles = 20,
		outerTiles = 60,
		outputMult = 4.5,
		planetHp = 4500,
		planetSize = { 5, 6 },
		targetPlanets = 100,
		raiderLevel = 4,
	},
	{
		name = "Colossi",
		innerTiles = 30,
		outerTiles = 50,
		outputMult = 9,
		planetHp = 4500,
		planetSize = { 7, 7 },
		targetPlanets = 5,
		raiderLevel = 5,
	},
} :: { Layer }

-- The colossi sit inside the core shell band, about 40 tiles from the centre.
Layers.STARTING_BAND = 1
Layers.COLOSSI = 7
Layers.BLACK_HOLE_TILES = 20

return Layers
