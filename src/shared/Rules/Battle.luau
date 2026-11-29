--!strict
-- The hidden battle layer. Both sides' formations face off front to front and fight in
-- 1-second rounds, as fast as possible. Ported from prototype v7 main.gd (_combatants, _simulate).
--
-- Distance between two ships = layers behind their own front lines + 1. Each round both sides
-- pick targets, then all damage lands. EMPs self-destruct to kill shield ships outright and
-- switch off bombardment for a minute. Shield ships soak hits aimed at ships they cover, and
-- their shield layer blocks everything but EMPs.
--
-- simulate() never changes the fleets it's given: it works on copies and returns them.

local Combat = require("../Config/Combat")
local Types = require("../Types")
local Formation = require("./Formation")

type Ship = Types.Ship
type Fleet = Types.Fleet

type Combatant = {
	ship: Ship,
	fleet: Fleet,
	depth: number,
	mult: number,
	atk: number,
	range: number,
	covers: { Ship },
}

type Side = "a" | "b"

export type SideResult = {
	fleets: { Fleet }, -- copies with HP and shields after the battle
	dealt: number, -- damage dealt, including damage soaked by shield layers
	empsFired: number,
	bombsDisabled: number,
	lost: { Ship }, -- ships destroyed
	seedDefeated: boolean,
	alive: number,
}

export type BattleResult = {
	rounds: number,
	winner: Side?, -- nil when both sides still stand after the round limit
	a: SideResult,
	b: SideResult,
}

local Battle = {}

local function copyShip(s: Ship): Ship
	local c = table.clone(s)
	if s.hulls then
		local hulls = {}
		for i, h in s.hulls do
			hulls[i] = table.clone(h)
		end
		c.hulls = hulls
	end
	return c
end

local function copyFleet(f: Fleet): Fleet
	local ships = {}
	for i, s in f.ships do
		ships[i] = copyShip(s)
	end
	local c = table.clone(f)
	c.ships = ships
	return c
end

local function combatants(fleets: { Fleet }): { Combatant }
	local out: { Combatant } = {}
	for _, f in fleets do
		local st = Formation.stats(f)
		for i, s in f.ships do
			local fl = st.flags[i]
			local covers = {}
			for _, ci in fl.covers do
				table.insert(covers, f.ships[ci])
			end
			table.insert(out, {
				ship = s,
				fleet = f,
				depth = fl.depth,
				mult = fl.mult,
				atk = fl.atk,
				range = fl.range,
				covers = covers,
			})
		end
	end
	return out
end

local function alive(side: { Combatant }): { Combatant }
	local out = {}
	for _, c in side do
		if c.ship.hp > 0 then
			table.insert(out, c)
		end
	end
	return out
end

local function frontOf(list: { Combatant }): number
	local f = math.huge
	for _, c in list do
		f = math.min(f, c.depth)
	end
	return f
end

local function newSideResult(fleets: { Fleet }): SideResult
	return {
		fleets = fleets,
		dealt = 0,
		empsFired = 0,
		bombsDisabled = 0,
		lost = {},
		seedDefeated = false,
		alive = 0,
	}
end

-- Fights attackers (side a) against defenders (side b) at time `now` (seconds).
function Battle.simulate(attackers: { Fleet }, defenders: { Fleet }, now: number): BattleResult
	local fa, fb = {}, {}
	for i, f in attackers do
		fa[i] = copyFleet(f)
	end
	for i, f in defenders do
		fb[i] = copyFleet(f)
	end
	local sa, sb = combatants(fa), combatants(fb)
	local res = { a = newSideResult(fa), b = newSideResult(fb) }

	local rounds = 0
	local stall = 0
	for _ = 1, Combat.BATTLE_MAX_ROUNDS do
		local la, lb = alive(sa), alive(sb)
		if #la == 0 or #lb == 0 then
			break
		end
		rounds += 1
		local hits: { { any } } = {}
		local acted = false
		local doomed: { [string]: boolean } = {} -- ships an EMP already hit this round
		for _, side in { { la, lb, "a" }, { lb, la, "b" } } do
			local mine: { Combatant } = side[1]
			local foe: { Combatant } = side[2]
			local who: Side = side[3]
			local myFront, foeFront = frontOf(mine), frontOf(foe)
			for _, c in mine do
				local kind = c.ship.kind
				local myD = c.depth - myFront
				if kind == "emp" then
					local inReach = {}
					for _, e in foe do
						if not doomed[e.ship.id] and myD + e.depth - foeFront + 1 <= c.range then
							local ek = e.ship.kind
							if ek == "shield" or (ek == "bomb" and (e.fleet.bombOffUntil or 0) <= now) then
								table.insert(inReach, e)
							end
						end
					end
					if #inReach > 0 then
						for _, e in inReach do
							doomed[e.ship.id] = true
							if e.ship.kind == "shield" then
								table.insert(hits, { e, e.ship.hp + 1, who, true })
							else
								e.fleet.bombOffUntil = now + Combat.EMP_DISABLE
								res[who].bombsDisabled += 1
							end
						end
						c.ship.hp = 0
						res[who].empsFired += 1
						acted = true
					end
				elseif c.atk > 0 then
					local best: Combatant? = nil
					local bestD = math.huge
					for _, e in foe do
						local d = myD + e.depth - foeFront + 1
						if
							d <= c.range
							and (d < bestD or (d == bestD and best ~= nil and e.ship.hp < best.ship.hp))
						then
							best = e
							bestD = d
						end
					end
					if best then
						table.insert(hits, { best, c.atk * c.mult, who, false })
					end
				end
			end
		end
		for _, hit in hits do
			local e: Combatant = hit[1]
			local dmg: number = hit[2]
			local who: Side = hit[3]
			local isEmp: boolean = hit[4]
			local ship = e.ship
			if ship.hp > 0 then
				if not isEmp and ship.kind ~= "shield" then
					for _, cs in e.covers do
						if cs.hp > 0 then
							ship = cs -- shield ships soak hits aimed at ships they cover
							break
						end
					end
				end
				if isEmp then
					ship.sp = 0 -- an EMP goes straight through the shield layer
				end
				local absorbed = math.min(dmg, ship.sp or 0)
				if absorbed > 0 then
					ship.sp = (ship.sp or 0) - absorbed
					dmg -= absorbed
				end
				local take = math.min(dmg, ship.hp)
				ship.hp -= take
				res[who].dealt += take + absorbed
				acted = true
			end
		end
		if acted then
			stall = 0
		else
			stall += 1
			if stall >= 2 then
				break
			end
		end
	end

	for _, pair in { { sa, res.a }, { sb, res.b } } do
		local side: { Combatant } = pair[1]
		local r: SideResult = pair[2]
		for _, c in side do
			if c.ship.hp <= 0 then
				c.ship.hp = 0
				table.insert(r.lost, c.ship)
				if c.ship.kind == "seed" then
					r.seedDefeated = true
				end
			else
				r.alive += 1
			end
		end
	end
	local winner: Side? = nil
	if res.a.alive > 0 and res.b.alive == 0 then
		winner = "a"
	elseif res.b.alive > 0 and res.a.alive == 0 then
		winner = "b"
	end
	return { rounds = rounds, winner = winner, a = res.a, b = res.b }
end

return Battle
