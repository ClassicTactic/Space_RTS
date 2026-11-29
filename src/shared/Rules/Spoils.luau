--!strict
-- What a win can drop: speed-ups and player shields, better toward the core but rarely the
-- best. Source: GDD "Loot Drops" with the proposed rarity bands in Config/Loot.

local Loot = require("../Config/Loot")
local Layers = require("../Config/Layers")

export type Drop = {
	kind: string, -- "speedup" | "shield"
	minutes: number,
}

local Spoils = {}

local function tiersUpTo(list: { number }, best: number): { number }
	local out = {}
	for _, m in list do
		if m <= best then
			table.insert(out, m)
		end
	end
	return out
end

-- Picks a tier from a ladder: top 1%, one below 5%, any lower 30% (spread evenly), else none.
local function pick(tiers: { number }, roll: number, scale: number): number?
	local n = #tiers
	if n == 0 then
		return nil
	end
	local top = Loot.DROP_TOP * scale
	local second = Loot.DROP_SECOND * scale
	local lower = Loot.DROP_LOWER * scale
	if roll < top then
		return tiers[n]
	end
	roll -= top
	if n >= 2 then
		if roll < second then
			return tiers[n - 1]
		end
		roll -= second
	end
	if n >= 3 and roll < lower then
		local i = 1 + math.floor(roll / lower * (n - 2))
		return tiers[math.clamp(i, 1, n - 2)]
	end
	return nil
end

-- Rolls the drops for one win in a layer. `random()` returns a number in [0, 1).
function Spoils.roll(layer: number, random: () -> number): { Drop }
	local drops: { Drop } = {}
	local i = math.clamp(layer, 1, #Layers.LIST)
	local speed = pick(tiersUpTo(Loot.SPEEDUP_TIERS, Loot.BEST_SPEEDUP[i]), random(), 1)
	if speed then
		table.insert(drops, { kind = "speedup", minutes = speed })
	end
	local shield = pick(tiersUpTo(Loot.SHIELD_TIERS, Loot.BEST_SHIELD[i]), random(), Loot.SHIELD_DROP_SCALE)
	if shield then
		table.insert(drops, { kind = "shield", minutes = shield })
	end
	return drops
end

-- A raider group's stash, per resource.
function Spoils.raiderStash(layer: number): { number }
	local mult = Layers.LIST[math.clamp(layer, 1, #Layers.LIST)].outputMult
	local v = Loot.RAIDER_STASH * mult
	return { v, v, v, v }
end

return Spoils
