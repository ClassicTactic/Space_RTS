--!strict
-- Shapes of the data that moves between systems and between server and phone.

local Ships = require("./Config/Ships")
local Auras = require("./Config/Auras")

export type ShipKind = Ships.ShipKind
export type AuraType = Auras.AuraType

-- One { Flux, Struct, Sil, Carb } amount.
export type Amounts = { number }

-- Work that finishes at a set time: an upgrade to `level`.
export type Job = {
	startedAt: number,
	duration: number, -- seconds
	level: number,
	cost: Amounts, -- refunded in full if cancelled
}

export type Hull = {
	aura: AuraType?, -- nil until the player picks a type
	level: number, -- 0 = not leveled yet, so no aura
	upgrade: Job?,
}

export type Ship = {
	id: string,
	kind: ShipKind,
	level: number,
	hp: number,
	sp: number?, -- shield layer HP (shield ships)
	-- Position on the fleet map. Front of the formation is the highest x.
	x: number,
	y: number,
	rot: number, -- quarter turns, 0 to 3
	hulls: { Hull }?,
	-- Owned ships only:
	fleet: string?, -- the fleet it's in; nil = a straggler in the ship inventory
	hpAt: number?, -- when hp/sp were last set (regeneration counts from here)
	upgrade: Job?,
}

export type Fleet = {
	id: string,
	ships: { Ship },
	bombOffUntil: number?, -- time (s) until which EMPs have disabled this fleet's bombardment
}

-- One item waiting in a craft queue.
export type CraftItem = {
	kind: ShipKind,
	level: number,
	duration: number, -- seconds
	cost: Amounts,
}

-- A crafter's queue. The first item started at startedAt; each next one starts when the
-- one before it finishes.
export type Queue = {
	startedAt: number,
	items: { CraftItem },
}

-- A fleet's own settings (where it is on the map lives with the galaxy).
export type FleetInfo = {
	name: string,
	autofill: boolean,
	cooldownUntil: number, -- can't start an attack before this
	lastCombat: number, -- for "out of combat" regeneration
	-- Saved map position, so the fleet comes back where it was:
	x: number?,
	y: number?,
	charges: { full: number, fillingSince: number }?,
	bombOffUntil: number?, -- EMPs switched off this fleet's bombardment until then
}

export type Items = {
	speedup: { [string]: number }, -- minutes -> count
	shield: { [string]: number },
}

-- Everything a player owns. Saved as one record per player (milestone 4).
export type Profile = {
	version: number,
	userId: number,
	name: string,
	created: number,
	resources: Amounts,
	resAt: number, -- when resources were last settled
	ships: { [string]: Ship },
	fleets: { [string]: FleetInfo },
	queues: { [string]: Queue }, -- by crafter ship id
	items: Items,
	shieldUntil: number, -- player shield (any kind) ends at this time
	shieldKind: string?, -- "new" | "defeat" | "item" | nil
	planets: { number },
	presets: { { [string]: any } },
	nextId: number,
	tutorial: number,
	guild: string?,
	stats: { [string]: number },
	inbox: { { [string]: any } }, -- battle reports and transmissions, newest first
	incomePerMin: Amounts?, -- from planets, worked out by the server on each settle
	netPerMin: Amounts?, -- income minus upkeep (what the phone counts with between updates)
	flags: { [string]: boolean }, -- one-off things already shown (reminders and the like)
	galaxy: number?, -- the galaxy this player belongs to (galaxy directory id)
	friends: { [string]: string }, -- user id -> name
	blocked: { [string]: string }, -- user id -> name; their transmissions never arrive
	receivedAt: number, -- last guild resource transfer received
	accolades: { string },
	loyalty: { lastDay: number, streak: number }, -- daily loyalty rewards
	purchases: { string }, -- recent Robux purchase ids, so a receipt is never granted twice
	deleteAt: number, -- account deletion requested: wiped at this time (0 = not requested)
}

-- A timer that is never ticked: it stores when it started and how long it runs.
export type Timer = {
	startedAt: number,
	duration: number,
}

return {}
