--!strict
-- Levels, upgrade costs and times. Source: GDD "Ship Levels" and "Ship Menus", prototype v7 data.gd.

local Progression = {}

Progression.SEED_MAX_LEVEL = 11 -- also the cap for craft ships, warships and refineries
Progression.SECONDARY_MAX_LEVEL = 7
Progression.FLEETS_PER_SEED_LEVEL = 2 -- fleet cap = 2 x seed ship level; there is no ship cap

Progression.STAT_PER_LEVEL = 0.10 -- +10% of the level 1 value per level
Progression.COST_GROWTH = 1.5 -- each upgrade step costs 1.5x the one before (proposed in the GDD)
Progression.SECONDARY_TIME_GROWTH = 4.0 -- secondary ships: each step takes 4x as long
Progression.MAIN_TIME_GROWTH_EARLY = 2.5 -- warship, refinery, craft ship: x2.5 per level up to 5
Progression.MAIN_TIME_GROWTH_LATE = 1.5 -- then x1.5 per level from 6 to 11
Progression.SEED_UPGRADE_WARSHIPS = 5 -- seed upgrade = 5x a fully crafted warship at that level
Progression.AURA_COST_WARSHIPS = 3 -- aura level = 3x a warship upgrade step at that level (placeholder)
Progression.FLUX_UPKEEP_PER_LEVEL = 0.02 -- only Fluxium upkeep grows with level
Progression.CRAFT_FAST_PER_LEVEL = 0.02 -- craft ships above level 7 craft 2% faster per level
Progression.SEED_FLEET_HP_BASE = 0.05 -- seed ship fleet health bonus: 5% + 1% per seed ship level
Progression.SEED_FLEET_HP_PER_LEVEL = 0.01

return Progression
