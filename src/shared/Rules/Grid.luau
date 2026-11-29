--!strict
-- Tile maths for the world map. Tiles run from 1 to World.MAP_TILES on both axes, with the
-- black hole at the centre. Distance from the centre is Chebyshev (square rings), which is
-- how the layer bands on the map design are measured.

local World = require("../Config/World")
local Layers = require("../Config/Layers")

local Grid = {}

Grid.SIZE = World.MAP_TILES
Grid.CENTRE = (World.MAP_TILES + 1) / 2 -- 290.5 for a 580-tile map

-- A single number for a tile, for use as a table key.
function Grid.key(x: number, y: number): number
	return y * 4096 + x
end

function Grid.unkey(k: number): (number, number)
	return k % 4096, k // 4096
end

function Grid.inside(x: number, y: number): boolean
	return x >= 1 and y >= 1 and x <= Grid.SIZE and y <= Grid.SIZE
end

-- Rings out from the centre: 0 for the four middle tiles, 289 for the map edge.
function Grid.ring(x: number, y: number): number
	return math.floor(math.max(math.abs(x - Grid.CENTRE), math.abs(y - Grid.CENTRE)))
end

-- The galaxy layer a tile is in (1 = starting band ... 6 = core shell), or 0 inside the
-- black hole. Colossi (layer 7) are placed by the generator, not by band.
function Grid.layerAt(x: number, y: number): number
	local r = Grid.ring(x, y)
	if r < Layers.BLACK_HOLE_TILES then
		return 0
	end
	for i = 1, Layers.COLOSSI - 1 do
		local band = Layers.LIST[i]
		if r >= band.innerTiles and r < band.outerTiles then
			return i
		end
	end
	return 1
end

function Grid.inBlackHole(x: number, y: number): boolean
	return Grid.ring(x, y) < Layers.BLACK_HOLE_TILES
end

-- Chunks are World.CHUNK_TILES square, numbered from 0.
function Grid.chunkOf(x: number, y: number): (number, number)
	return (x - 1) // World.CHUNK_TILES, (y - 1) // World.CHUNK_TILES
end

function Grid.chunkKey(cx: number, cy: number): number
	return cy * 256 + cx
end

Grid.CHUNKS = math.ceil(World.MAP_TILES / World.CHUNK_TILES)

-- Chebyshev distance between two tiles (moves can be diagonal).
function Grid.dist(ax: number, ay: number, bx: number, by: number): number
	return math.max(math.abs(ax - bx), math.abs(ay - by))
end

-- Edge-touching neighbours (a corner touch doesn't count for planet contact or engaging).
Grid.EDGE = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
-- All eight neighbours, for movement.
Grid.ALL = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

function Grid.edgeTouching(ax: number, ay: number, bx: number, by: number): boolean
	return math.abs(ax - bx) + math.abs(ay - by) == 1
end

return Grid
