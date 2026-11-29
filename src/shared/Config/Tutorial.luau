--!strict
-- The guided first run, in play order. Source: GDD "New Player Tutorial", adapted to the
-- single world map (no sector or planet maps). Each step finishes when its trigger happens:
-- a request the player makes ("move", "craft"...), a game event ("raiders", "capture"), or
-- "ack" when the player just reads it and taps Next.

export type Step = {
	id: string,
	title: string,
	text: string,
	trigger: string,
}

local Tutorial = {}

Tutorial.STEPS = {
	{
		id = "awaken",
		title = "Awakening",
		text = "Your seed ship comes online beside your first planet. It carries the gene seed: protect it, and it will grow an empire.",
		trigger = "ack",
	},
	{
		id = "heatmap",
		title = "The galaxy",
		text = "Pinch out (or tap Map) to see the whole galaxy as a heat map. The black hole sits at the core, where planets are richest and most fought over.",
		trigger = "sawHeatMap",
	},
	{
		id = "home",
		title = "Your planet",
		text = "Tap your planet. Gold tiles around it are contact tiles: fleets standing there can attack it or guard it.",
		trigger = "tappedPlanet",
	},
	{
		id = "fleet",
		title = "Fleet 1",
		text = "Each fleet is one tile on the map. Tap Fleet 1, then Fleet, to open its formation.",
		trigger = "openedFleet",
	},
	{
		id = "formation",
		title = "Formations",
		text = "Move or rotate a ship, then Save formation. The seed ship's aura reaches 3 tiles, the warship's 2, and shield ships cover 1 tile around them. The front faces right.",
		trigger = "setFormation",
	},
	{
		id = "preset",
		title = "Presets",
		text = "Save this layout to a preset slot so you can load it onto any fleet later.",
		trigger = "savePreset",
	},
	{
		id = "craft",
		title = "Crafting",
		text = "Tap the seed ship and craft a railgun. Crafted ships join the crafter's fleet if there's room.",
		trigger = "craft",
	},
	{
		id = "split",
		title = "Two fleets",
		text = "Split the warship into its own fleet and leave it on your planet. An unguarded planet can be taken without a fight.",
		trigger = "split",
	},
	{
		id = "fold",
		title = "Folding",
		text = "Select Fleet 1, tap Fold and pick a tile near a neutral planet. Folding uses a charge; each fleet holds 2 and they refill over 3 hours each.",
		trigger = "fold",
	},
	{
		id = "raiders",
		title = "Raiders",
		text = "Raiders guard neutral planets. Move onto a tile touching them, tap them and choose Engage. Battles are instant and the report arrives in your Inbox.",
		trigger = "raiders",
	},
	{
		id = "report",
		title = "Reports",
		text = "Open your Inbox to read the battle report. Every fleet that fought waits 30 seconds before it can attack again.",
		trigger = "openedInbox",
	},
	{
		id = "capture",
		title = "Capture",
		text = "Attack the planet until its health reaches 0 with your seed ship on a gold contact tile. Refineries and bombardment ships damage planets.",
		trigger = "capture",
	},
	{
		id = "upgrade",
		title = "Grow",
		text = "Upgrade the seed ship. Each level adds 2 to your fleet cap and lets your other ships level higher.",
		trigger = "upgradeSeed",
	},
	{
		id = "upkeep",
		title = "Upkeep",
		text = "Ships cost upkeep every minute. If a resource runs out, your cheapest ship paying it is lost every 3 seconds. Your new player shield pauses upkeep for 3 days.",
		trigger = "ack",
	},
	{
		id = "seed",
		title = "Protect the seed ship",
		text = "Ships heal over time, but if the seed ship falls you lose every planet, your fleets fold away and most resources are gone.",
		trigger = "ack",
	},
	{
		id = "encircle",
		title = "Encircle",
		text = "Fill every contact tile around a planet with your fleets to shield it from attacks. Gold-ringed giants need a guild.",
		trigger = "ack",
	},
} :: { Step }

-- Triggers the phone may report itself (things only the phone sees).
Tutorial.CLIENT_TRIGGERS = {
	ack = true,
	sawHeatMap = true,
	tappedPlanet = true,
	openedFleet = true,
	openedInbox = true,
}

return Tutorial
