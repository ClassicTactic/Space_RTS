--!strict
-- Shapes of the data that moves between systems and between server and phone.

local Ships = require("./Config/Ships")
local Auras = require("./Config/Auras")

export type ShipKind = Ships.ShipKind
export type AuraType = Auras.AuraType

-- One { Flux, Struct, Sil, Carb } amount.
export type Amounts = { number }

export type Hull = {
	aura: AuraType?, -- nil until the player picks a type
	level: number, -- 0 = not leveled yet, so no aura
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
}

export type Fleet = {
	id: string,
	ships: { Ship },
	bombOffUntil: number?, -- time (s) until which EMPs have disabled this fleet's bombardment
}

-- A timer that is never ticked: it stores when it started and how long it runs.
export type Timer = {
	startedAt: number,
	duration: number,
}

return {}
