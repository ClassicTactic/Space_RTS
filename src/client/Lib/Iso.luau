--!strict
-- Where tiles sit in the 3D world. The map lies flat on y = 0 and the camera looks at it
-- from an isometric angle, so tile (x, y) is a square of TILE studs at (x, 0, y).

local Iso = {}

Iso.TILE = 4 -- studs per tile

function Iso.centre(x: number, y: number): Vector3
	return Vector3.new((x - 0.5) * Iso.TILE, 0, (y - 0.5) * Iso.TILE)
end

-- The tile under a world position.
function Iso.tileAt(pos: Vector3): (number, number)
	return math.floor(pos.X / Iso.TILE) + 1, math.floor(pos.Z / Iso.TILE) + 1
end

-- Where a ray hits the map plane, or nil if it points up.
function Iso.hitPlane(origin: Vector3, dir: Vector3): Vector3?
	if math.abs(dir.Y) < 1e-6 then
		return nil
	end
	local t = -origin.Y / dir.Y
	if t < 0 then
		return nil
	end
	return origin + dir * t
end

return Iso
