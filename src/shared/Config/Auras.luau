--!strict
-- Aura hulls. Only leveled hulls give auras. Source: GDD "Auras" and prototype v7 data.gd.

export type AuraType = "damage" | "speed" | "special"

local Auras = {}

Auras.TYPES = { "damage", "speed", "special" } :: { AuraType }
Auras.DAMAGE_PER_LEVEL = 0.05 -- +5% damage per level
Auras.SPEED_PER_LEVEL = 0.8 -- time between shots x0.8 per level; overlapping Speed auras multiply
Auras.SPECIAL_SHIELD_PER_LEVEL = 0.02 -- shield ships: +2% shield HP per level
Auras.SPECIAL_BOMB_PER_LEVEL = 0.25 -- bombardment: +0.25% output cut per hit, per level

return Auras
