--!strict
-- Attacking planets. A fleet on one of a planet's contact tiles with refineries or
-- bombardment ships in reach wears its HP down every second. Bombardment ships within 2
-- tiles also cut the planet's output (2.5% a hit every 30 s, up to 20%), and refineries
-- harvest half the planet's output while they attack. At 0 HP the planet is captured the
-- moment the attacker's seed ship is on a contact tile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local Config = Shared:WaitForChild("Config")
local Formation = (require :: any)(Rules:WaitForChild("Formation"))
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))
local Economy = (require :: any)(Rules:WaitForChild("Economy"))
local Levels = (require :: any)(Rules:WaitForChild("Levels"))
local Spoils = (require :: any)(Rules:WaitForChild("Spoils"))
local Combat = (require :: any)(Config:WaitForChild("Combat"))
local Ships = (require :: any)(Config:WaitForChild("Ships"))

local Signal = (require :: any)(Shared:WaitForChild("Signal"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local CombatSystem = require(script.Parent.Combat)

local Capture = {}

-- Guild rules plug in here in milestone 6: may this player capture a guild-size planet?
Capture.canTakeGuildPlanet = function(_p: any): boolean
	return false
end

-- Called after a capture so guild planets can be shared with the whole guild.
Capture.captured = nil :: ((p: any, planetId: number) -> ())?

-- Fired with (userId, planetId) after any capture.
Capture.taken = Signal.new()

type Siege = { planet: number, owner: number, lastHarass: number }

local sieges: { [string]: Siege } = {} -- fleet id -> siege

-- Chebyshev distance from a tile to a planet's block.
local function distToBlock(planet: any, x: number, y: number): number
	local dx = math.max(planet.x - x, 0, x - (planet.x + planet.size - 1))
	local dy = math.max(planet.y - y, 0, y - (planet.y + planet.size - 1))
	return math.max(dx, dy)
end

-- Who holds every contact tile of a planet: "u<userId>" for one player, "g<guildId>" for
-- members of one guild, or nil when the ring isn't closed.
function Capture.encircledBy(planetId: number): string?
	local player: number? = nil
	local guild: string? = nil
	local samePlayer, sameGuild = true, true
	for _, t in Galaxy.contactTiles(planetId) do
		local f = Galaxy.occupant(t[1], t[2])
		if not f or f.kind ~= "player" then
			return nil
		end
		if player == nil then
			player = f.owner
			guild = f.guild
		end
		samePlayer = samePlayer and f.owner == player
		sameGuild = sameGuild and guild ~= nil and f.guild == guild
	end
	if samePlayer and player then
		return `u{player}`
	elseif sameGuild and guild then
		return `g{guild}`
	end
	return nil
end

local function fleetHasSeedOnContact(userId: number, planetId: number): boolean
	local p = PlayerData.get(userId)
	if not p then
		return false
	end
	for _, t in Galaxy.contactTiles(planetId) do
		local f = Galaxy.occupant(t[1], t[2])
		if f and f.owner == userId and f.kind == "player" then
			for _, s in ProfileRules.fleetShips(p, f.id) do
				if s.kind == "seed" and s.hp > 0 then
					return true
				end
			end
		end
	end
	return false
end

local function stopSiegesOn(planetId: number)
	for fid, s in sieges do
		if s.planet == planetId then
			sieges[fid] = nil
		end
	end
end

function Capture.take(p: any, planetId: number)
	local s = Galaxy.planets[planetId]
	local planet = Galaxy.planet(planetId)
	local wasNeutral = s.owner == nil
	local oldOwner = s.owner
	stopSiegesOn(planetId)
	PlayerData.givePlanet(p, planetId)
	s.hp = planet.maxHp
	s.hpAt = Galaxy.now()
	s.lastHitAt = 0
	Galaxy.planetChanged(planetId)
	ProfileRules.count(p, "captures")
	if wasNeutral then
		-- Neutral planets give up their stash too.
		local limit = 0
		for _, f in Galaxy.fleetsOf(p.userId) do
			if Galaxy.contactPlanet(f.x, f.y) == planetId then
				limit += Formation.stats(ProfileRules.fleetOf(p, f.id)).capLimit
			end
		end
		local loot = ProfileRules.takeFrom(Spoils.raiderStash(planet.layer), limit)
		ProfileRules.gain(p, loot)
	end
	PlayerData.changed(p.userId)
	PlayerData.toast(p.userId, `Planet {planetId} captured`)
	if oldOwner then
		PlayerData.toast(oldOwner, `You lost planet {planetId}`)
	end
	local hook = Capture.captured
	if hook then
		hook(p, planetId)
	end
	Capture.taken:fire(p.userId, planetId)
end

-- Damage per second a fleet deals to a planet from where it stands, and its bombardment ships.
local function siegePower(
	p: any,
	fid: string,
	onContact: boolean,
	now: number
): (number, number, number, number)
	local fleet = ProfileRules.fleetOf(p, fid)
	local stats = Formation.stats(fleet)
	local dps, bombs, harassBonus, refineries = 0, 0, 0, 0
	local bombsOn = (fleet.bombOffUntil or 0) <= now
	for i, s in fleet.ships do
		local def = Ships.DEFS[s.kind]
		local flags = stats.flags[i]
		if s.kind == "bomb" and bombsOn then
			bombs += 1
			harassBonus += flags.harassBonus
			if onContact and flags.depth < def.prange then
				dps += Levels.stat(s.kind, s.level, "patk") * flags.mult
			end
		elseif s.kind == "refinery" then
			refineries += 1
			if onContact and flags.depth < def.prange then
				dps += Levels.stat(s.kind, s.level, "patk") * flags.mult
			end
		end
	end
	return dps, bombs, harassBonus, refineries
end

local function onAttack(player: Player, fleetId: string, planetId: number)
	local p = PlayerData.get(player.UserId)
	local f = Galaxy.fleets[fleetId]
	local planet = Galaxy.map.planets[planetId]
	if not p or not f or f.owner ~= player.UserId or f.kind ~= "player" then
		Net.fail("That isn't your fleet")
	end
	if not planet then
		Net.fail("No such planet")
	end
	local s = Galaxy.planets[planetId]
	if s.owner == player.UserId then
		Net.fail("That planet is already yours")
	end
	if s.owner and p.guild and s.guild == p.guild then
		Net.fail("That planet belongs to your guild")
	end
	if s.raiders then
		Net.fail("Beat the raiders guarding it first")
	end
	if planet.needsGuild and not Capture.canTakeGuildPlanet(p) then
		Net.fail("Guild planets can only be taken by a guild")
	end
	if distToBlock(planet, f.x, f.y) > 2 then
		Net.fail("Move to the planet's gold contact tiles first (bombardment works from 2 tiles away)")
	end
	local now = Galaxy.now()
	local onContact = Galaxy.contactPlanet(f.x, f.y) == planetId
	local dps, bombs = siegePower(p, fleetId, onContact, now)
	if dps <= 0 and bombs == 0 then
		Net.fail("This fleet needs refineries or bombardment ships to attack planets")
	end
	ProfileRules.dropShield(p, now)
	PlayerData.changed(p.userId)
	sieges[fleetId] = { planet = planetId, owner = player.UserId, lastHarass = now }
	CombatSystem.fought:fire(player.UserId, s.owner or 0)
	return true
end

local function tick()
	local now = Galaxy.now()
	local hits: { [number]: number } = {}
	for fid, siege in sieges do
		local f = Galaxy.fleets[fid]
		local p = PlayerData.get(siege.owner)
		local planet = Galaxy.map.planets[siege.planet]
		local s = Galaxy.planets[siege.planet]
		local valid = f ~= nil and p ~= nil and f.move == nil and s.owner ~= siege.owner
		if valid and f and p then
			if distToBlock(planet, f.x, f.y) > 2 then
				valid = false
			else
				local onContact = Galaxy.contactPlanet(f.x, f.y) == siege.planet
				-- An encircled planet only takes damage from fleets in the ring.
				local ringHolder = Capture.encircledBy(siege.planet)
				local dps, bombs, harassBonus, refineries = siegePower(p, fid, onContact, now)
				if
					ringHolder
					and ringHolder ~= `u{siege.owner}`
					and not (p.guild and ringHolder == `g{p.guild}`)
				then
					dps = 0
				end
				if dps > 0 then
					hits[siege.planet] = (hits[siege.planet] or 0) + dps
				end
				-- Bombardment: one hit per ship every 30 seconds.
				if bombs > 0 and s.owner and now - siege.lastHarass >= Combat.HARASS_EVERY then
					siege.lastHarass = now
					local cur = Galaxy.planetHarass(siege.planet)
					local add = bombs * Combat.HARASS_PER_HIT + harassBonus
					s.harass = math.min(Combat.HARASS_CAP, cur + add)
					s.harassAt = now
					Galaxy.planetChanged(siege.planet)
				end
				-- Refineries harvest half the planet's output each while attacking.
				if refineries > 0 then
					local share = math.min(1, refineries * Combat.REFINERY_HARVEST)
					local yields = Economy.yields(planet.output, Galaxy.planetHarass(siege.planet))
					local gain = {}
					for r = 1, 4 do
						gain[r] = yields[r] * share / 60
					end
					ProfileRules.gain(p, gain)
					PlayerData.changed(p.userId)
				end
			end
		end
		if not valid then
			sieges[fid] = nil
		end
	end
	for planetId, dps in hits do
		local s = Galaxy.planets[planetId]
		local hp = Galaxy.planetHp(planetId)
		s.hp = math.max(0, hp - dps)
		s.hpAt = now
		s.lastHitAt = now
		Galaxy.planetChanged(planetId)
	end
	-- Capture any planet at 0 HP whose attacker has a seed ship touching it.
	for fid, siege in table.clone(sieges) do
		local s = Galaxy.planets[siege.planet]
		if sieges[fid] and s.hp <= 0 and fleetHasSeedOnContact(siege.owner, siege.planet) then
			local p = PlayerData.get(siege.owner)
			if p then
				Capture.take(p, siege.planet)
			end
		end
	end
end

function Capture.init()
	Net.on("attackPlanet", onAttack)
	Net.on("stopAttack", function(player: Player, fleetId: string)
		local siege = sieges[fleetId]
		if siege and siege.owner == player.UserId then
			sieges[fleetId] = nil
		end
		return true
	end)
end

function Capture.sieging(fleetId: string): number?
	local s = sieges[fleetId]
	return s and s.planet
end

function Capture.start()
	task.spawn(function()
		while true do
			task.wait(1)
			local ok, err = pcall(tick)
			if not ok then
				warn(`[Capture] {err}`)
			end
		end
	end)
end

return Capture
