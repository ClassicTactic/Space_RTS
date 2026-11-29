--!strict
-- Loot drops and store tiers. Source: GDD "Loot Drops" and "Monetization". Minutes.

local Loot = {}

Loot.SPEEDUP_TIERS = { 0.5, 1, 3, 5, 10, 15, 30, 60, 180, 480, 720, 1440, 4320, 10080, 21600, 43200 }
Loot.SHIELD_TIERS = { 180, 480, 720, 1440, 4320, 10080, 21600, 43200 }

-- Best drop per layer (index matches Layers.LIST).
Loot.BEST_SPEEDUP = { 30, 30, 60, 180, 720, 1440, 1440 }
Loot.BEST_SHIELD = { 180, 180, 480, 1440, 4320, 10080, 10080 }

Loot.DROP_TOP = 0.01 -- top tier for the layer
Loot.DROP_SECOND = 0.05 -- one tier below the top
Loot.DROP_LOWER = 0.30 -- any lower tier
Loot.SHIELD_DROP_SCALE = 0.4 -- shields are rarer than speed-ups at every tier

Loot.RAIDER_STASH = 400 -- per resource, x the layer's output multiplier
Loot.GUILD_STASH = 2500

return Loot
