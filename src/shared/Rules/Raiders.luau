--!strict
-- Neutral forces: the raider group guarding each neutral planet, and the stronger defenders
-- on colossi. Their fleets are built the same way every time from the planet and layer,
-- so nothing about them needs saving except whether they've been beaten.

local Ships = require("../Config/Ships")
local Layers = require("../Config/Layers")
local Levels = require("./Levels")
local Formation = require("./Formation")
local Types = require("../Types")

type Fleet = Types.Fleet
type ShipKind = Ships.ShipKind

local Raiders = {}

Raiders.RESPAWN = 30 * 60 -- seconds before a beaten group returns to a planet still neutral

-- Ship lists by raider level (Layers.LIST[n].raiderLevel). Toward the core they bring more
-- ships, at higher levels.
local GROUPS: { { ShipKind } } = {
	{ "warship", "railgun", "railgun", "shield", "emp" },
	{ "warship", "railgun", "railgun", "railgun", "shield", "shield", "emp" },
	{ "warship", "warship", "railgun", "railgun", "railgun", "shield", "shield", "emp", "emp", "bomb" },
	{
		"warship",
		"warship",
		"railgun",
		"railgun",
		"railgun",
		"railgun",
		"shield",
		"shield",
		"shield",
		"emp",
		"emp",
		"bomb",
	},
	{
		"warship",
		"warship",
		"warship",
		"railgun",
		"railgun",
		"railgun",
		"railgun",
		"railgun",
		"railgun",
		"shield",
		"shield",
		"shield",
		"shield",
		"emp",
		"emp",
		"emp",
	},
}

function Raiders.shipLevel(raiderLevel: number): number
	return math.min(1 + (raiderLevel - 1) * 2, 11)
end

-- The guard fleet for a planet in `layer`.
function Raiders.fleetFor(id: string, layer: number): Fleet
	local level = Layers.LIST[layer].raiderLevel
	local shipLevel = Raiders.shipLevel(level)
	local fleet: Fleet = { id = id, ships = {} }
	for i, kind in GROUPS[level] do
		local lv = math.min(shipLevel, Levels.maxLevel(kind))
		local s: Types.Ship = {
			id = `{id}#{i}`,
			kind = kind,
			level = lv,
			hp = Levels.stat(kind, lv, "hp"),
			sp = if kind == "shield" then Levels.stat(kind, lv, "shield") else nil,
			x = 0,
			y = 0,
			rot = 0,
			hulls = if Ships.DEFS[kind].hulls > 0
				then { { aura = "damage", level = math.min(level, lv) } }
				else nil,
		}
		if Formation.autoPlace(fleet, s) then
			table.insert(fleet.ships, s)
		end
	end
	return fleet
end

return Raiders
