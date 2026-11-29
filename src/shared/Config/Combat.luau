--!strict
-- Battles, regeneration, shields and planet attacks. Source: GDD "Combat Resolution",
-- "Health Regeneration", "Planet Health" and prototype v7 data.gd. Times are in seconds.

local Combat = {}

Combat.BATTLE_MAX_ROUNDS = 60 -- simulated 1-second rounds before both sides withdraw
Combat.ENGAGE_COOLDOWN = 30 -- after attacking or defending, a fleet can't attack for 30 s
Combat.OUT_OF_COMBAT = 30 -- "out of combat" = no battle in the last 30 s
Combat.EMP_DISABLE = 60 -- EMPs disable bombardment ships for 1 minute

Combat.SHIELD_REGEN_PER_MIN = 50 -- shield layers, out of combat only
Combat.PLANET_REGEN_PER_MIN = 10 -- planets, while nothing attacks them
Combat.REFINERY_HARVEST = 0.5 -- each refinery on a gold tile takes 50% of a planet's output

Combat.HARASS_EVERY = 30 -- each bombardment ship hits every 30 s
Combat.HARASS_PER_HIT = 2.5 -- % output removed per hit
Combat.HARASS_CAP = 20 -- max % output cut on one planet
Combat.HARASS_RECOVER_PER_MIN = 2.5 -- % recovered per minute after the shelling stops

Combat.NEW_PLAYER_SHIELD = 3 * 24 * 3600 -- 3 days, upkeep paused
Combat.NEW_PLAYER_WARN = 3600 -- reminder an hour before it ends
Combat.SEED_DEFEAT_SHIELD = 3 * 3600 -- 3 hours after the seed ship falls
Combat.UPKEEP_FAIL_EVERY = 3 -- seconds between ship losses while an upkeep resource is empty

return Combat
