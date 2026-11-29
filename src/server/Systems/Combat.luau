--!strict
-- Battles between fleets on the map: engaging, raiders attacking fleets that stop next to
-- them, raiding moons, cooldowns, loot, battle reports and seed ship defeat.
-- Every battle is simulated instantly with shared/Rules/Battle; only the server's result counts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local Config = Shared:WaitForChild("Config")
local Battle = (require :: any)(Rules:WaitForChild("Battle"))
local Formation = (require :: any)(Rules:WaitForChild("Formation"))
local Grid = (require :: any)(Rules:WaitForChild("Grid"))
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))
local Spoils = (require :: any)(Rules:WaitForChild("Spoils"))
local Ships = (require :: any)(Config:WaitForChild("Ships"))
local World = (require :: any)(Config:WaitForChild("World"))
local Layers = (require :: any)(Config:WaitForChild("Layers"))
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local Movement = require(script.Parent.Movement)
local PlayerData = require(script.Parent.PlayerData)
local PvE = require(script.Parent.PvE)
local Economy = require(script.Parent.Economy)

local Combat = {}

-- Fired with (attackerUserId, defenderUserId) whenever a player attacks something,
-- so other systems (guild alerts, tutorial) can react.
Combat.fought = Signal.new()

-- Before a battle starts, another system may lock the fleets involved (shared galaxy, M5).
-- Returns a release function, or nil and a reason when the fleets are busy elsewhere.
Combat.lock = nil :: ((ids: { string }) -> ((() -> ())?, string?))?

-- Players online on another server of the galaxy. GalaxyShare sets this: `fleet` gives a
-- fleet as it fights from the shared snapshot, `info` the player's shared details (name,
-- shield, guild, resources), and `send` passes a change to the server holding their profile,
-- which applies it with Combat.applyRemote.
Combat.remote = nil :: {
	fleet: (userId: number, fleetId: string) -> any?,
	info: (userId: number) -> any?,
	send: (userId: number, msg: { [string]: any }) -> (),
}?

-- Guilds set this to apply a guild change (joined, left, kicked) sent from another server.
Combat.guildChanged = nil :: ((userId: number, msg: { [string]: any }) -> ())?

-- The remote hooks when this player's profile lives on another server, else nil.
local function remoteFor(userId: number): any
	local remote = Combat.remote
	if remote and userId > 0 and not PlayerData.get(userId) and PlayerData.elsewhere(userId) then
		return remote
	end
	return nil
end

local function sideName(f: any): string
	if f.kind ~= "player" then
		return f.name
	end
	local p = PlayerData.get(f.owner)
	if p then
		return p.name
	end
	local remote = remoteFor(f.owner)
	local info = remote and remote.info(f.owner)
	return if info and info.name then info.name else "A player"
end

-- The fleet as it fights now (HP regenerated up to this moment).
local function battleFleet(f: any, now: number): any?
	if f.kind == "player" then
		local remote = remoteFor(f.owner)
		if remote then
			return remote.fleet(f.owner, f.id)
		end
		local p = PlayerData.ensure(f.owner)
		if not p or not p.fleets[f.id] then
			return nil
		end
		for _, s in ProfileRules.fleetShips(p, f.id) do
			ProfileRules.regen(p, s, now)
		end
		local fleet = ProfileRules.fleetOf(p, f.id)
		local copy = { id = fleet.id, ships = {}, bombOffUntil = fleet.bombOffUntil }
		for _, s in fleet.ships do
			table.insert(copy.ships, table.clone(s))
		end
		return copy
	end
	return PvE.fleetFor(f)
end

local function countKinds(ships: { any }): { [string]: number }
	local out = {}
	for _, s in ships do
		out[s.kind] = (out[s.kind] or 0) + 1
	end
	return out
end

local function sendReport(userId: number, report: { [string]: any })
	local remote = remoteFor(userId)
	if remote then
		remote.send(userId, { kind = "report", report = report })
		return
	end
	local p = PlayerData.ensure(userId)
	if p and report.fromId and p.blocked and p.blocked[tostring(report.fromId)] then
		return -- they blocked the sender
	end
	if p then
		ProfileRules.addToInbox(p, report)
		PlayerData.changed(userId)
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		Net.push(player, NetDefs.PUSHES.report, report)
	end
end

-- Delivers a report or transmission to a player wherever their profile is held.
function Combat.deliver(userId: number, entry: { [string]: any })
	sendReport(userId, entry)
end

-- Every fleet folds together to one random spot, the player loses all planets and most
-- resources, and gets a 3-hour shield.
function Combat.seedDefeat(userId: number)
	local remote = remoteFor(userId)
	if remote then
		remote.send(userId, { kind = "seedDefeat" })
		return
	end
	local p = PlayerData.ensure(userId)
	if not p then
		return
	end
	local now = Galaxy.now()
	for _, id in table.clone(p.planets) do
		local s = Galaxy.planets[id]
		if s and s.owner == userId then
			s.owner = nil
			s.ownerName = nil
			s.guild = nil
			Galaxy.planetChanged(id)
			PvE.planetFreed(id)
		end
	end
	ProfileRules.seedDefeat(p, now)
	local x, y
	for _ = 1, 40 do
		local tx, ty = math.random(1, Grid.SIZE), math.random(1, Grid.SIZE)
		if Grid.layerAt(tx, ty) >= 1 then
			x, y = Galaxy.freeTileNear(tx, ty, 10)
			if x then
				break
			end
		end
	end
	if x and y then
		for _, f in Galaxy.fleetsOf(userId) do
			local fx, fy = Galaxy.freeTileNear(x, y, 12)
			if fx and fy then
				Movement.fold(f, fx, fy, true)
			end
		end
	end
	PlayerData.changed(userId)
	PlayerData.toast(userId, "Your seed ship fell. Your fleets folded away and a 3-hour shield is up")
end

-- Fights `attackers` (all owned by one player, or a neutral group) against one defender
-- fleet. Applies damage, losses, cooldowns, loot and reports. Returns the battle result.
function Combat.fight(attackers: { any }, defender: any): any?
	local now = Galaxy.now()
	local ids = { defender.id }
	for _, f in attackers do
		table.insert(ids, f.id)
	end
	local release: (() -> ())? = nil
	local lock = Combat.lock
	if lock then
		local r, why = lock(ids)
		if not r then
			return nil, why or "Those fleets are busy"
		end
		release = r
	end

	local aFleets, bFleets = {}, {}
	for _, f in attackers do
		local bf = battleFleet(f, now)
		if bf then
			table.insert(aFleets, bf)
		end
	end
	local df = battleFleet(defender, now)
	if df then
		table.insert(bFleets, df)
	end
	if #aFleets == 0 or #bFleets == 0 then
		if release then
			release()
		end
		return nil, "Nothing to fight"
	end
	for _, f in attackers do
		Movement.halt(f)
	end
	Movement.halt(defender)

	local result = Battle.simulate(aFleets, bFleets, now)
	local lead = attackers[1]
	local layer = math.max(1, Grid.layerAt(defender.x, defender.y))
	local attackerWon = result.winner == "a"
	local defenderWon = result.winner == "b"

	-- Apply each side.
	local function applySide(mapFleets: { any }, after: { any }, won: boolean)
		local f1 = mapFleets[1]
		local remote = if f1.kind == "player" then remoteFor(f1.owner) else nil
		if remote then
			remote.send(f1.owner, { kind = "battle", after = after, won = won, at = now })
		elseif f1.kind == "player" then
			local p = PlayerData.ensure(f1.owner)
			if p then
				local gone = ProfileRules.applyBattle(p, after, now)
				for _, fid in gone do
					Galaxy.remove(fid)
				end
				ProfileRules.count(p, if won then "wins" else "losses")
				PlayerData.changed(p.userId)
			end
		else
			local alive = 0
			for _, s in after[1].ships do
				if s.hp > 0 then
					alive += 1
				end
			end
			if alive == 0 then
				PvE.beaten(f1)
			else
				PvE.setFleet(f1.id, after[1])
			end
		end
	end
	applySide(attackers, result.a.fleets, attackerWon)
	applySide({ defender }, result.b.fleets, defenderWon)

	-- Loot: the winner takes resources up to its capture limit, and may find items.
	local loot = { 0, 0, 0, 0 }
	local drops = {}
	if attackerWon and lead.kind == "player" then
		local winner = PlayerData.get(lead.owner)
		local limit = ProfileRules.captureLimit(result.a.fleets)
		if winner then
			local remote = if defender.kind == "player" then remoteFor(defender.owner) else nil
			if remote then
				local info = remote.info(defender.owner)
				if info and info.resources then
					loot = ProfileRules.takeFrom(info.resources, limit)
					remote.send(defender.owner, { kind = "spend", amount = loot })
				end
			elseif defender.kind == "player" then
				local loser = PlayerData.ensure(defender.owner)
				if loser then
					Economy.settle(loser, now)
					loot = ProfileRules.takeFrom(loser.resources, limit)
					ProfileRules.spend(loser, loot)
					PlayerData.changed(loser.userId)
				end
			else
				local p = Galaxy.planet(defender.planet)
				loot = ProfileRules.takeFrom(Spoils.raiderStash(p.layer), limit)
			end
			ProfileRules.gain(winner, loot)
			drops = Spoils.roll(layer, math.random)
			for _, d in drops do
				ProfileRules.addItem(winner, d.kind, d.minutes)
			end
			PlayerData.changed(winner.userId)
		end
	end

	local base = {
		kind = "battle",
		at = now,
		x = defender.x,
		y = defender.y,
		attacker = sideName(lead),
		defender = sideName(defender),
		rounds = result.rounds,
		winner = if attackerWon then "attacker" elseif defenderWon then "defender" else "none",
		attackerLost = countKinds(result.a.lost),
		defenderLost = countKinds(result.b.lost),
		attackerDealt = math.floor(result.a.dealt),
		defenderDealt = math.floor(result.b.dealt),
		loot = loot,
		drops = drops,
	}
	if lead.kind == "player" then
		local r = table.clone(base)
		r.side = "attacker"
		sendReport(lead.owner, r)
	end
	if defender.kind == "player" then
		local r = table.clone(base)
		r.side = "defender"
		sendReport(defender.owner, r)
	end

	if release then
		release()
	end
	if result.a.seedDefeated and lead.kind == "player" then
		Combat.seedDefeat(lead.owner)
	end
	if result.b.seedDefeated and defender.kind == "player" then
		Combat.seedDefeat(defender.owner)
	end
	Combat.fought:fire(
		if lead.kind == "player" then lead.owner else 0,
		if defender.kind == "player" then defender.owner else 0
	)
	return result
end

local function canAttackNow(p: any, fid: string, now: number): boolean
	local info = p.fleets[fid]
	return info ~= nil and info.cooldownUntil <= now and ProfileRules.hasMain(p, fid)
end

local function onEngage(player: Player, fleetId: string, targetId: string)
	local p = PlayerData.get(player.UserId)
	local f = Galaxy.fleets[fleetId]
	local target = Galaxy.fleets[targetId]
	if not p or not f or f.owner ~= player.UserId or f.kind ~= "player" then
		Net.fail("That isn't your fleet")
	end
	if not target or target.owner == player.UserId or target.kind == "bot" then
		Net.fail("Pick an enemy fleet")
	end
	if not Grid.edgeTouching(f.x, f.y, target.x, target.y) then
		Net.fail("Your fleet must be on a tile touching the enemy (not just a corner)")
	end
	local now = Galaxy.now()
	if not canAttackNow(p, fleetId, now) then
		Net.fail("That fleet is cooling down after its last battle")
	end
	local remote = if target.kind == "player" then remoteFor(target.owner) else nil
	if remote then
		local info = remote.info(target.owner)
		if not info then
			Net.fail("That player isn't reachable right now")
		end
		if (info.shieldUntil or 0) > now then
			Net.fail("That player is protected by a shield")
		end
		if info.guild and info.guild == p.guild then
			Net.fail("That's a guild mate")
		end
	elseif target.kind == "player" then
		local tp = PlayerData.ensure(target.owner)
		if not tp then
			Net.fail("That player isn't reachable right now")
		end
		if ProfileRules.shielded(tp, now) then
			Net.fail("That player is protected by a shield")
		end
		if tp.guild and tp.guild == p.guild then
			Net.fail("That's a guild mate")
		end
	end
	-- Gang up: every one of the player's fleets touching the target and ready joins in.
	local attackers = { f }
	for _, other in Galaxy.neighbours(target.x, target.y) do
		if
			other.id ~= f.id
			and other.owner == player.UserId
			and other.kind == "player"
			and canAttackNow(p, other.id, now)
		then
			table.insert(attackers, other)
		end
	end
	ProfileRules.dropShield(p, now)
	local result, why = Combat.fight(attackers, target)
	if not result then
		Net.fail(why or "The battle couldn't start")
	end
	return { winner = result.winner, rounds = result.rounds }
end

-- Raiders and defenders attack any unshielded player fleet that ends its move touching them.
local function onArrived(f: any)
	if f.kind ~= "player" or not Galaxy.fleets[f.id] then
		return
	end
	local p = PlayerData.get(f.owner)
	if not p or ProfileRules.shielded(p, Galaxy.now()) then
		return
	end
	for _, other in Galaxy.neighbours(f.x, f.y) do
		if (other.kind == "raider" or other.kind == "defender") and Galaxy.fleets[f.id] then
			Combat.fight({ other }, f)
		end
	end
end

-- Moons: a raid drains the fleet's damage over 10 seconds from the moon's HP, and turns it
-- into resources. Outside the core it doesn't drop the player's shield.
local function onRaidMoon(player: Player, fleetId: string, moonId: number)
	local p = PlayerData.get(player.UserId)
	local f = Galaxy.fleets[fleetId]
	local moon = Galaxy.map.moons[moonId]
	local hp = Galaxy.moonHp[moonId]
	if not p or not f or f.owner ~= player.UserId or f.kind ~= "player" then
		Net.fail("That isn't your fleet")
	end
	if not moon or not hp then
		Net.fail("That moon is gone")
	end
	if not Grid.edgeTouching(f.x, f.y, moon.x, moon.y) then
		Net.fail("Move next to the moon first")
	end
	local now = Galaxy.now()
	if not canAttackNow(p, fleetId, now) then
		Net.fail("That fleet is cooling down after its last battle")
	end
	local fleet = ProfileRules.fleetOf(p, fleetId)
	local stats = Formation.stats(fleet)
	local dps = Formation.damageAt(stats, 1)
	for i, s in fleet.ships do
		local patk = (Ships.DEFS[s.kind] :: any).patk
		if patk > 0 and stats.flags[i].depth < Ships.DEFS[s.kind].prange then
			dps += patk * stats.flags[i].mult
		end
	end
	local drained = math.min(hp, dps * World.MOON_RAID_SECONDS)
	if drained <= 0 then
		Net.fail("This fleet can't damage the moon")
	end
	local planet = Galaxy.planet(moon.planet)
	if planet.layer >= Layers.COLOSSI - 1 then
		ProfileRules.dropShield(p, now)
	end
	local each = drained * 2 * Layers.LIST[planet.layer].outputMult
	local loot = ProfileRules.takeFrom({ each, each, each, each }, stats.capLimit)
	ProfileRules.gain(p, loot)
	local drops = Spoils.roll(planet.layer, math.random)
	for _, d in drops do
		ProfileRules.addItem(p, d.kind, d.minutes)
	end
	p.fleets[fleetId].cooldownUntil = now + 30
	p.fleets[fleetId].lastCombat = now
	ProfileRules.count(p, "moons")
	local left = hp - drained
	if left <= 0 then
		PvE.moonDestroyed(moonId)
	else
		Galaxy.setMoonHp(moonId, left)
	end
	sendReport(p.userId, {
		kind = "moon",
		at = now,
		x = moon.x,
		y = moon.y,
		drained = math.floor(drained),
		destroyed = left <= 0,
		loot = loot,
		drops = drops,
	})
	return { loot = loot, drops = drops }
end

-- Applies a change sent by another server to a player whose profile is held here.
function Combat.applyRemote(userId: number, msg: { [string]: any })
	local p = PlayerData.get(userId)
	if not p then
		return
	end
	local now = Galaxy.now()
	if msg.kind == "battle" then
		local gone = ProfileRules.applyBattle(p, msg.after, msg.at or now)
		for _, fid in gone do
			Galaxy.remove(fid)
		end
		ProfileRules.count(p, if msg.won then "wins" else "losses")
		PlayerData.changed(userId)
	elseif msg.kind == "spend" then
		Economy.settle(p, now)
		local take = ProfileRules.takeFrom(p.resources, msg.amount)
		ProfileRules.spend(p, take)
		PlayerData.changed(userId)
	elseif msg.kind == "report" then
		sendReport(userId, msg.report)
	elseif msg.kind == "seedDefeat" then
		Combat.seedDefeat(userId)
	elseif msg.kind == "gain" then
		Economy.settle(p, now)
		ProfileRules.gain(p, msg.amount)
		p.receivedAt = now
		PlayerData.changed(userId)
		if msg.note then
			PlayerData.toast(userId, msg.note)
		end
	elseif msg.kind == "guild" then
		local hook = Combat.guildChanged
		if hook then
			hook(userId, msg)
		end
	end
end

function Combat.init()
	Net.on("engage", onEngage)
	Net.on("raidMoon", onRaidMoon)
	Movement.arrived:connect(onArrived)
end

return Combat
