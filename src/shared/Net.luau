--!strict
-- Every request a phone may send, and the push messages the server sends back.
-- The server checks each request's arguments against these shapes before any system sees it.
--
-- Shapes:  "int" whole number, "num" any finite number, "str" short text (up to 200 chars),
--          "text" long text (up to 1,000), "bool", "id" short id text (up to 40 chars),
--          "ints" list of up to 64 whole numbers, "ids" list of up to 64 ids,
--          "table" a plain table the system validates itself. A "?" suffix means optional.

local Net = {}

Net.FOLDER = "Remotes"
Net.REQUEST = "Request" -- RemoteFunction: (action, ...args) -> (ok, result | error text)
Net.PUSH = "Push" -- RemoteEvent: server -> phone (kind, data)

Net.ACTIONS = {
	-- Milestone 2: map and movement
	hello = {},
	watch = { "ints" }, -- chunk keys the phone is showing
	heat = {},
	move = { "id", "int", "int" }, -- fleet, x, y
	fold = { "id", "int", "int" },
	stop = { "id" },

	-- Milestone 3: fleets and fighting
	craft = { "id", "id" }, -- crafter ship, ship kind
	cancelCraft = { "id", "int" }, -- crafter ship, queue position
	upgrade = { "id" },
	cancelUpgrade = { "id" },
	upgradeAll = { "id", "id" }, -- fleet, ship kind
	setAura = { "id", "int", "id" }, -- ship, hull, aura type
	auraUpgrade = { "id", "int" },
	speedUp = { "id", "id", "int?", "num" }, -- target ("ship" | "hull" | "queue"), id, hull, minutes
	useShield = { "num" },
	moveShip = { "id", "id?" }, -- ship, fleet (nil = ship inventory)
	split = { "id" }, -- main ship to lead the new fleet
	setFormation = { "id", "table" }, -- fleet, { [shipId] = { x, y, rot } }
	setAutofill = { "id", "bool" },
	savePreset = { "int", "id" },
	loadPreset = { "int", "id" },
	engage = { "id", "id" }, -- my fleet, enemy fleet
	attackPlanet = { "id", "int" },
	stopAttack = { "id" },
	raidMoon = { "id", "int" },

	-- Milestone 4: new players and test tools
	tutorial = { "id" }, -- a trigger only the phone sees ("ack", "sawHeatMap"...)
	skipTutorial = {},
	-- Milestone 6: social and guilds.
	transmit = { "int", "str", "text" }, -- to user, subject, body
	viewProfile = { "int", "id?" }, -- user, the fleet that was tapped
	setFriend = { "int", "bool" },
	setBlocked = { "int", "bool" },
	friends = {},
	renameFleet = { "id", "str" },
	guildCreate = { "str", "str" }, -- name, tag
	guildList = {},
	guildInfo = {},
	guildJoin = { "id" },
	guildLeave = {},
	guildInvite = { "int" },
	guildKick = { "int" },
	guildRank = { "int", "id" }, -- member, "member" | "officer" | "leader"
	guildMark = { "int", "id" }, -- planet, "home" | "target" | "none"
	guildChat = { "str" },
	guildBroadcast = { "str", "text" },
	guildOpen = { "bool" },
	transport = { "id", "id", "ints" }, -- my fleet, their fleet, { flux, struct, sil, carb }
	-- Milestone 7: store, loyalty and support.
	store = {},
	claimLoyalty = {},
	ticket = { "id", "table", "str?" }, -- type, answers in order, device
	requestDelete = {},
	cancelDelete = {},
	tickets = {}, -- admins: recent open tickets
	replyTicket = { "id", "text" },
	dev = { "id", "num?" }, -- test place tools: "resources", "finish", "skip" (seconds)
} :: { [string]: { string } }

-- Push kinds.
Net.PUSHES = {
	fleet = "fleet", -- a fleet on the map changed (moved, folded, appeared)
	fleetGone = "fleetGone",
	planet = "planet", -- a planet's owner, HP or output cut changed
	profile = "profile", -- the player's own data changed
	toast = "toast", -- a short message to show on screen
	report = "report", -- a battle report
	moon = "moon", -- a moon's HP changed (nil HP = destroyed)
	guild = "guild", -- the player's guild changed (members, ranks, marks); refetch with guildInfo
	chat = "chat", -- a guild chat message
}

-- Rate limit for requests: a bucket of 30 that refills 15 per second.
Net.BURST = 30
Net.REFILL_PER_SEC = 15

return Net
