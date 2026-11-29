--!strict
-- Map size, movement and moons for a 1,000-player galaxy. Source: GDD "World Map Rework",
-- scaled to the 1,000-player decision in the design doc, and the map design board.

local World = {}

World.PLAYERS_PER_GALAXY = 1000
World.MAP_TILES = 580 -- the map is 580 x 580 tiles; the black hole sits at the centre
World.CHUNK_TILES = 20 -- phones load the map in 20 x 20-tile chunks

World.SECONDS_PER_TILE = 5 -- tile movement speed
World.FOLD_CHARGES = 2 -- per fleet
World.FOLD_RECHARGE = 3 * 3600 -- seconds per charge
World.NEW_FLEET_CHARGES = 1 -- a newly split or formed fleet starts with 1 charge

World.MOONS_PER_PLANET = 1 / 20
World.MOON_HP_SHARE = 0.5 -- a moon has half its planet's HP
World.MOON_RAID_SECONDS = 10 -- a raid drains 10 seconds of the fleet's damage

World.GUILD_MAX_MEMBERS = 100
World.GUILD_MAX_OFFICERS = 5

return World
