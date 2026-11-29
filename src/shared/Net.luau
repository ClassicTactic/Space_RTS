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
} :: { [string]: { string } }

-- Push kinds.
Net.PUSHES = {
	fleet = "fleet", -- a fleet on the map changed (moved, folded, appeared)
	fleetGone = "fleetGone",
	planet = "planet", -- a planet's owner, HP or output cut changed
	profile = "profile", -- the player's own data changed
	toast = "toast", -- a short message to show on screen
}

-- Rate limit for requests: a bucket of 30 that refills 15 per second.
Net.BURST = 30
Net.REFILL_PER_SEC = 15

return Net
