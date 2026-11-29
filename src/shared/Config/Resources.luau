--!strict
-- The four resources. Every per-resource list in the game uses this order:
-- { Fluxium, Structium, Silicon, Carbon }.
-- Source: GDD "Resources" and prototype v7 data.gd.

local Resources = {}

Resources.NAMES = { "Fluxium", "Structium", "Silicon", "Carbon" }
Resources.COUNT = 4

-- Share of planets that specialise in each resource.
Resources.PLANET_SHARE = { 0.15, 0.25, 0.25, 0.35 }

-- Outer rim output per minute for each specialty: [specialty][resource] = { min, max }.
-- Other layers multiply these by Layers.OUTPUT_MULT.
Resources.RIM_OUTPUT = {
	{ { 250, 350 }, { 350, 550 }, { 350, 550 }, { 400, 600 } }, -- Fluxium specialist
	{ { 100, 150 }, { 450, 700 }, { 350, 500 }, { 350, 500 } }, -- Structium specialist
	{ { 100, 150 }, { 350, 500 }, { 450, 700 }, { 350, 500 } }, -- Silicon specialist
	{ { 75, 150 }, { 350, 500 }, { 350, 500 }, { 500, 700 } }, -- Carbon specialist
}

-- What a brand new player owns.
Resources.START = { 400, 900, 400, 500 }

-- After a seed ship defeat, anything above these amounts is lost.
Resources.DEFEAT_FLOOR = { 1000, 2000, 2000, 5000 }

return Resources
