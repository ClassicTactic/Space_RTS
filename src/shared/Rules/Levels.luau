--!strict
-- Level, cost and time formulas. Ported from prototype v7 data.gd; numbers live in Config.
-- Costs are { Flux, Struct, Sil, Carb }. Times are in minutes.

local Ships = require("../Config/Ships")
local Progression = require("../Config/Progression")

type ShipKind = Ships.ShipKind

local Levels = {}

-- How much every stat is multiplied by at a level (level 11 = x2).
function Levels.statMult(level: number): number
	return 1 + Progression.STAT_PER_LEVEL * (level - 1)
end

-- A ship's stat at its level, e.g. Levels.stat("railgun", 3, "atk").
function Levels.stat(kind: ShipKind, level: number, key: string): number
	local def = Ships.DEFS[kind] :: any
	local base = def[key]
	if type(base) ~= "number" then
		return 0
	end
	return base * Levels.statMult(level)
end

function Levels.maxLevel(kind: ShipKind): number
	if Ships.SECONDARY[kind] then
		return Progression.SECONDARY_MAX_LEVEL
	end
	return Progression.SEED_MAX_LEVEL
end

function Levels.fleetCap(seedLevel: number): number
	return Progression.FLEETS_PER_SEED_LEVEL * seedLevel
end

local function roundHalfAwayFromZero(v: number): number
	if v >= 0 then
		return math.floor(v + 0.5)
	end
	return -math.floor(-v + 0.5)
end

-- Cost of the upgrade step INTO this level. Level 1 is the crafting price.
function Levels.stepCost(kind: ShipKind, level: number): { number }
	local base = Ships.DEFS[kind].cost
	local m = Progression.COST_GROWTH ^ (level - 1)
	local out = {}
	for i, c in base do
		out[i] = roundHalfAwayFromZero(c * m)
	end
	return out
end

-- Price of a ship crafted at a level: the level 1 price plus every upgrade step up to it.
function Levels.craftCost(kind: ShipKind, level: number): { number }
	local out = { 0, 0, 0, 0 }
	if #Ships.DEFS[kind].cost == 0 then
		return out
	end
	for l = 1, level do
		local s = Levels.stepCost(kind, l)
		for i = 1, 4 do
			out[i] += s[i]
		end
	end
	return out
end

-- Minutes for the upgrade step INTO this level. Level 1 is the level 1 craft time.
function Levels.stepTime(kind: ShipKind, level: number): number
	local base = Ships.DEFS[kind].time
	if Ships.SECONDARY[kind] then
		return base * Progression.SECONDARY_TIME_GROWTH ^ (level - 1)
	end
	local early = math.min(level, 5) - 1
	local late = math.max(level - 5, 0)
	return base * Progression.MAIN_TIME_GROWTH_EARLY ^ early * Progression.MAIN_TIME_GROWTH_LATE ^ late
end

-- Crafting at a level takes every step's time added together.
function Levels.craftTime(kind: ShipKind, level: number): number
	local total = 0
	for l = 1, level do
		total += Levels.stepTime(kind, l)
	end
	return total
end

-- Seed ship upgrade into a level: 5x a fully crafted warship at that level.
function Levels.seedUpgradeCost(level: number): { number }
	local c = Levels.craftCost("warship", level)
	local out = {}
	for i, v in c do
		out[i] = v * Progression.SEED_UPGRADE_WARSHIPS
	end
	return out
end

function Levels.seedUpgradeTime(level: number): number
	return Levels.craftTime("warship", level) * Progression.SEED_UPGRADE_WARSHIPS
end

-- Cost and minutes to upgrade a ship from its current level to the next.
function Levels.upgradeCost(kind: ShipKind, fromLevel: number): { number }
	if kind == "seed" then
		return Levels.seedUpgradeCost(fromLevel + 1)
	end
	return Levels.stepCost(kind, fromLevel + 1)
end

function Levels.upgradeTime(kind: ShipKind, fromLevel: number): number
	if kind == "seed" then
		return Levels.seedUpgradeTime(fromLevel + 1)
	end
	return Levels.stepTime(kind, fromLevel + 1)
end

-- Why an upgrade can't start, or nil if it can.
function Levels.upgradeBlock(kind: ShipKind, level: number, seedLevel: number): string?
	if level >= Levels.maxLevel(kind) then
		return "max level"
	end
	if kind ~= "seed" and level >= seedLevel then
		return "can't pass the seed ship's level"
	end
	return nil
end

-- Leveling an aura hull into a level: 3x a warship upgrade step at that level.
function Levels.auraCost(level: number): { number }
	local c = Levels.stepCost("warship", level)
	local out = {}
	for i, v in c do
		out[i] = v * Progression.AURA_COST_WARSHIPS
	end
	return out
end

function Levels.auraTime(level: number): number
	return Levels.stepTime("warship", level) * Progression.AURA_COST_WARSHIPS
end

-- Level a newly crafted ship comes out at. Main ships always start at 1;
-- secondary ships come out at the crafter's level, up to 7.
function Levels.craftLevel(crafterLevel: number, kind: ShipKind): number
	if Ships.DEFS[kind].main then
		return 1
	end
	return math.min(crafterLevel, Progression.SECONDARY_MAX_LEVEL)
end

-- Minutes to craft a ship. Craft ships above level 7 are 2% faster per level.
function Levels.craftTimeFor(crafterKind: ShipKind, crafterLevel: number, kind: ShipKind): number
	local minutes = Levels.craftTime(kind, Levels.craftLevel(crafterLevel, kind))
	if crafterKind == "craft" and crafterLevel > 7 then
		minutes *= 1 - Progression.CRAFT_FAST_PER_LEVEL * (crafterLevel - 7)
	end
	return minutes
end

-- Why a crafter can't craft a kind of ship, or nil if it can.
function Levels.craftBlock(crafterKind: ShipKind, kind: ShipKind): string?
	if crafterKind ~= "seed" and crafterKind ~= "craft" then
		return "only seed ships and craft ships can craft"
	end
	if crafterKind == "craft" and Ships.DEFS[kind].main then
		return "craft ships build secondary ships only"
	end
	if kind == "seed" then
		return "seed ships can't be crafted"
	end
	return nil
end

-- Upkeep per minute. Only Fluxium upkeep grows with level (+2% of level 1 per level).
function Levels.upkeep(kind: ShipKind, level: number): { number }
	local u = Ships.DEFS[kind].upkeep
	return { u[1] * (1 + Progression.FLUX_UPKEEP_PER_LEVEL * (level - 1)), u[2], u[3], u[4] }
end

-- Total crafted value, used to pick the cheapest ship when upkeep fails.
function Levels.craftedValue(kind: ShipKind, level: number): number
	if #Ships.DEFS[kind].cost == 0 then
		return math.huge
	end
	local c = Levels.craftCost(kind, level)
	return c[1] + c[2] + c[3] + c[4]
end

-- Seed ship fleet health bonus as a fraction (level 1 = 0.06, level 11 = 0.16).
function Levels.seedFleetHpBonus(seedLevel: number): number
	return Progression.SEED_FLEET_HP_BASE + Progression.SEED_FLEET_HP_PER_LEVEL * seedLevel
end

return Levels
