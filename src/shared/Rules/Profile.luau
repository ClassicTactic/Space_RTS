--!strict
-- Everything a player can do to their own ships, worked out from timestamps:
-- crafting queues, upgrades, aura hulls, speed-ups, fleets and the ship inventory.
-- Pure functions on a Profile table so the server, the phone (for previews) and the tests
-- all use the same rules. Functions that can fail return an error message, or nil when done.

local Ships = require("../Config/Ships")
local Resources = require("../Config/Resources")
local Combat = require("../Config/Combat")
local Auras = require("../Config/Auras")
local Progression = require("../Config/Progression")
local Types = require("../Types")
local Levels = require("./Levels")
local Formation = require("./Formation")

type Profile = Types.Profile
type Ship = Types.Ship
type Fleet = Types.Fleet
type ShipKind = Ships.ShipKind
type Amounts = Types.Amounts

local Profile = {}

Profile.VERSION = 1
Profile.PRESET_SLOTS = 3

-- Events settle() reports, so the server can tell the player and place new ships on the map.
export type Event = {
	kind: string, -- "crafted" | "upgraded" | "aura"
	ship: string,
	level: number?,
}

local function newId(p: Profile, prefix: string): string
	local id = `{prefix}{p.nextId}`
	p.nextId += 1
	return id
end

local function newShip(p: Profile, kind: ShipKind, level: number, now: number): Ship
	local s: Ship = {
		id = newId(p, "s"),
		kind = kind,
		level = level,
		hp = Levels.stat(kind, level, "hp"),
		sp = if kind == "shield" then Levels.stat(kind, level, "shield") else nil,
		x = 0,
		y = 0,
		rot = 0,
		hulls = nil,
		fleet = nil,
		hpAt = now,
	}
	local hulls = Ships.DEFS[kind].hulls
	if hulls > 0 then
		local list = {}
		for _ = 1, hulls do
			table.insert(list, { aura = nil, level = 0 })
		end
		s.hulls = list
	end
	return s
end

function Profile.fleetIdFor(p: Profile, n: number): string
	return `{p.userId}:{n}`
end

-- A brand new player: starting resources, the starting fleet and the 3-day new player shield.
function Profile.new(userId: number, name: string, now: number): Profile
	local p: Profile = {
		version = Profile.VERSION,
		userId = userId,
		name = name,
		created = now,
		resources = table.clone(Resources.START),
		resAt = now,
		ships = {},
		fleets = {},
		queues = {},
		items = { speedup = {}, shield = {} },
		shieldUntil = now + Combat.NEW_PLAYER_SHIELD,
		shieldKind = "new",
		planets = {},
		presets = {},
		nextId = 1,
		tutorial = 0,
		guild = nil,
		stats = {},
		inbox = {},
		incomePerMin = { 0, 0, 0, 0 },
		netPerMin = { 0, 0, 0, 0 },
		flags = {},
		friends = {},
		blocked = {},
		receivedAt = 0,
		accolades = {},
		loyalty = { lastDay = -1, streak = 0 },
		purchases = {},
		deleteAt = 0,
	}
	local fid = Profile.fleetIdFor(p, 1)
	p.nextId = 2
	p.fleets[fid] = { name = "Fleet 1", autofill = true, cooldownUntil = 0, lastCombat = 0 }
	for _, kind in Ships.START_FLEET do
		local s = newShip(p, kind, 1, now)
		local fleet = Profile.fleetOf(p, fid)
		if Formation.autoPlace(fleet, s) then
			s.fleet = fid
		end
		p.ships[s.id] = s
	end
	return p
end

-- Brings a saved profile up to the current format. Old saves keep everything they have and
-- gain any field added since, with its default.
function Profile.migrate(data: any, userId: number, name: string, now: number): Profile
	local fresh = Profile.new(userId, name, now)
	if type(data) ~= "table" then
		return fresh
	end
	for k, v in fresh :: any do
		if data[k] == nil then
			-- New fields get defaults, but an old player never gets a second starting fleet.
			if k ~= "ships" and k ~= "fleets" then
				data[k] = v
			else
				data[k] = {}
			end
		end
	end
	for _, bag in { "speedup", "shield" } do
		if type(data.items[bag]) ~= "table" then
			data.items[bag] = {}
		end
	end
	for _, info in data.fleets do
		info.cooldownUntil = info.cooldownUntil or 0
		info.lastCombat = info.lastCombat or 0
		if info.autofill == nil then
			info.autofill = true
		end
	end
	data.version = Profile.VERSION
	data.userId = userId
	return data :: Profile
end

-- Ships in a fleet, in a stable order.
function Profile.fleetShips(p: Profile, fid: string): { Ship }
	local out = {}
	for _, s in p.ships do
		if s.fleet == fid then
			table.insert(out, s)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function Profile.fleetOf(p: Profile, fid: string): Fleet
	local info = p.fleets[fid]
	return { id = fid, ships = Profile.fleetShips(p, fid), bombOffUntil = info and info.bombOffUntil }
end

function Profile.stragglers(p: Profile): { Ship }
	local out = {}
	for _, s in p.ships do
		if s.fleet == nil then
			table.insert(out, s)
		end
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

function Profile.seed(p: Profile): Ship?
	for _, s in p.ships do
		if s.kind == "seed" then
			return s
		end
	end
	return nil
end

function Profile.seedLevel(p: Profile): number
	local s = Profile.seed(p)
	return if s then s.level else 1
end

function Profile.fleetIds(p: Profile): { string }
	local out = {}
	for fid in p.fleets do
		table.insert(out, fid)
	end
	table.sort(out, function(a, b)
		-- Fleet 1 first: compare the number after the colon.
		local na = tonumber(string.match(a, ":(%d+)$")) or 0
		local nb = tonumber(string.match(b, ":(%d+)$")) or 0
		return na < nb
	end)
	return out
end

function Profile.fleetCount(p: Profile): number
	local n = 0
	for _ in p.fleets do
		n += 1
	end
	return n
end

function Profile.fleetCap(p: Profile): number
	return Levels.fleetCap(Profile.seedLevel(p))
end

function Profile.shielded(p: Profile, now: number): boolean
	return p.shieldUntil > now
end

-- Resources --------------------------------------------------------------------------------

function Profile.canAfford(p: Profile, cost: Amounts): boolean
	for i = 1, 4 do
		if (cost[i] or 0) > p.resources[i] + 1e-9 then
			return false
		end
	end
	return true
end

function Profile.spend(p: Profile, cost: Amounts)
	for i = 1, 4 do
		p.resources[i] = math.max(0, p.resources[i] - (cost[i] or 0))
	end
end

function Profile.gain(p: Profile, amounts: Amounts)
	for i = 1, 4 do
		p.resources[i] += amounts[i] or 0
	end
end

local function costText(cost: Amounts): string
	local parts = {}
	for i = 1, 4 do
		if (cost[i] or 0) > 0 then
			table.insert(parts, `{math.ceil(cost[i])} {Resources.NAMES[i]}`)
		end
	end
	return table.concat(parts, ", ")
end

local function needResources(cost: Amounts): string
	return `Not enough resources (needs {costText(cost)})`
end

-- Regeneration -----------------------------------------------------------------------------

-- HP and shield after regeneration up to `now`. Ships heal a flat amount per minute; shield
-- layers come back 50 per minute, out of combat only.
function Profile.regen(p: Profile, s: Ship, now: number)
	local fid = s.fleet
	local info = if fid then p.fleets[fid] else nil
	local since = s.hpAt or now
	local outOfCombat = math.max(since, if info then info.lastCombat + Combat.OUT_OF_COMBAT else since)
	local fleet = if fid then Profile.fleetOf(p, fid) else nil
	local maxHp = Formation.maxHp(s, fleet)
	local perMin = Ships.DEFS[s.kind].regenPerMin
	s.hp = math.min(maxHp, s.hp + math.max(0, now - since) / 60 * perMin)
	if s.kind == "shield" then
		local maxSp = Formation.maxShield(s, nil)
		s.sp =
			math.min(maxSp, (s.sp or 0) + math.max(0, now - outOfCombat) / 60 * Combat.SHIELD_REGEN_PER_MIN)
	end
	s.hpAt = now
end

-- Timed work -------------------------------------------------------------------------------

local function jobDone(j: Types.Job, now: number): boolean
	return now >= j.startedAt + j.duration
end

-- The level a ship is working toward, or its current level.
local function pendingLevel(s: Ship): number
	return if s.upgrade then s.upgrade.level else s.level
end

local function busyCrafting(p: Profile, s: Ship): boolean
	local q = p.queues[s.id]
	return q ~= nil and #q.items > 0
end

-- Finishes everything whose time has come: crafts, upgrades and aura levels.
-- Crafted ships join their crafter's fleet if there's room, or become stragglers.
function Profile.settle(p: Profile, now: number): { Event }
	local events: { Event } = {}
	for _, s in p.ships do
		local up = s.upgrade
		if up and jobDone(up, now) then
			Profile.regen(p, s, up.startedAt + up.duration)
			s.level = up.level
			s.upgrade = nil
			table.insert(events, { kind = "upgraded", ship = s.id, level = s.level })
		end
		for _, h in s.hulls or {} do
			local hu = h.upgrade
			if hu and jobDone(hu, now) then
				h.level = hu.level
				h.upgrade = nil
				table.insert(events, { kind = "aura", ship = s.id, level = h.level })
			end
		end
	end
	for crafterId, q in p.queues do
		local crafter = p.ships[crafterId]
		while #q.items > 0 and now >= q.startedAt + q.items[1].duration do
			local item = table.remove(q.items, 1) :: Types.CraftItem
			local doneAt = q.startedAt + item.duration
			q.startedAt = doneAt
			local s = newShip(p, item.kind, item.level, doneAt)
			p.ships[s.id] = s
			if crafter and crafter.fleet then
				local fleet = Profile.fleetOf(p, crafter.fleet)
				if Formation.autoPlace(fleet, s) then
					s.fleet = crafter.fleet
				end
			end
			table.insert(events, { kind = "crafted", ship = s.id, level = s.level })
		end
		if #q.items == 0 or not crafter then
			p.queues[crafterId] = nil
		end
	end
	if #events > 0 then
		Profile.autofill(p)
	end
	return events
end

-- When the next craft, upgrade or aura level finishes, or nil if nothing is running.
function Profile.nextDoneAt(p: Profile): number?
	local best: number? = nil
	local function consider(t: number)
		if best == nil or t < best then
			best = t
		end
	end
	for _, s in p.ships do
		if s.upgrade then
			consider(s.upgrade.startedAt + s.upgrade.duration)
		end
		for _, h in s.hulls or {} do
			if h.upgrade then
				consider(h.upgrade.startedAt + h.upgrade.duration)
			end
		end
	end
	for _, q in p.queues do
		if #q.items > 0 then
			consider(q.startedAt + q.items[1].duration)
		end
	end
	return best
end

-- Crafting ---------------------------------------------------------------------------------

function Profile.craft(p: Profile, crafterId: string, kind: ShipKind, now: number): string?
	local crafter = p.ships[crafterId]
	if not crafter then
		return "That ship is gone"
	end
	if not Ships.DEFS[kind] then
		return "Unknown ship"
	end
	local block = Levels.craftBlock(crafter.kind, kind)
	if block then
		return `Can't craft that: {block}`
	end
	if crafter.upgrade then
		return "A ship that's upgrading can't craft"
	end
	local q = p.queues[crafterId]
	if q and #q.items >= Ships.QUEUE_SLOTS then
		return "The craft queue is full"
	end
	local level = Levels.craftLevel(crafter.level, kind)
	local cost = Levels.craftCost(kind, level)
	if not Profile.canAfford(p, cost) then
		return needResources(cost)
	end
	Profile.spend(p, cost)
	local item: Types.CraftItem = {
		kind = kind,
		level = level,
		duration = Levels.craftTimeFor(crafter.kind, crafter.level, kind) * 60,
		cost = cost,
	}
	if not q or #q.items == 0 then
		p.queues[crafterId] = { startedAt = now, items = { item } }
	else
		table.insert(q.items, item)
	end
	return nil
end

-- Cancelling returns everything that item cost. Cancelling the first item starts the next now.
function Profile.cancelCraft(p: Profile, crafterId: string, index: number, now: number): string?
	local q = p.queues[crafterId]
	if not q or not q.items[index] then
		return "Nothing to cancel"
	end
	local item = table.remove(q.items, index) :: Types.CraftItem
	Profile.gain(p, item.cost)
	if index == 1 then
		q.startedAt = now
	end
	if #q.items == 0 then
		p.queues[crafterId] = nil
	end
	return nil
end

-- Folding cancels a craft ship's current craft (GDD: only folding does).
function Profile.cancelCurrentCrafts(p: Profile, fid: string, now: number)
	for _, s in Profile.fleetShips(p, fid) do
		if s.kind == "craft" and p.queues[s.id] then
			Profile.cancelCraft(p, s.id, 1, now)
		end
	end
end

-- Upgrades ---------------------------------------------------------------------------------

function Profile.upgrade(p: Profile, shipId: string, now: number): string?
	local s = p.ships[shipId]
	if not s then
		return "That ship is gone"
	end
	if s.upgrade then
		return "Already upgrading"
	end
	if (s.kind == "seed" or s.kind == "craft") and busyCrafting(p, s) then
		return "Finish or cancel its crafts first"
	end
	local block = Levels.upgradeBlock(s.kind, s.level, Profile.seedLevel(p))
	if block then
		return `Can't upgrade: {block}`
	end
	local cost = Levels.upgradeCost(s.kind, s.level)
	if not Profile.canAfford(p, cost) then
		return needResources(cost)
	end
	Profile.spend(p, cost)
	s.upgrade = {
		startedAt = now,
		duration = Levels.upgradeTime(s.kind, s.level) * 60,
		level = s.level + 1,
		cost = cost,
	}
	return nil
end

function Profile.cancelUpgrade(p: Profile, shipId: string): string?
	local s = p.ships[shipId]
	if not s or not s.upgrade then
		return "Nothing to cancel"
	end
	Profile.gain(p, s.upgrade.cost)
	s.upgrade = nil
	return nil
end

-- Starts an upgrade on every ship of a kind in a fleet that can take one. Returns how many.
function Profile.upgradeAll(p: Profile, fid: string, kind: ShipKind, now: number): number
	local n = 0
	for _, s in Profile.fleetShips(p, fid) do
		if s.kind == kind and Profile.upgrade(p, s.id, now) == nil then
			n += 1
		end
	end
	return n
end

-- Aura hulls -------------------------------------------------------------------------------

function Profile.setAura(p: Profile, shipId: string, hull: number, aura: string): string?
	local s = p.ships[shipId]
	local h = s and s.hulls and s.hulls[hull]
	if not h then
		return "No aura hull there"
	end
	if not table.find(Auras.TYPES, aura :: any) then
		return "Unknown aura"
	end
	h.aura = aura :: any
	return nil
end

function Profile.auraUpgrade(p: Profile, shipId: string, hull: number, now: number): string?
	local s = p.ships[shipId]
	local h = s and s.hulls and s.hulls[hull]
	if not s or not h then
		return "No aura hull there"
	end
	if h.upgrade then
		return "This hull is already leveling"
	end
	if h.aura == nil then
		return "Pick an aura type first"
	end
	local target = h.level + 1
	if target > s.level then
		return "An aura can't pass its ship's level"
	end
	if target > Progression.SEED_MAX_LEVEL then
		return "Max level"
	end
	local cost = Levels.auraCost(target)
	if not Profile.canAfford(p, cost) then
		return needResources(cost)
	end
	Profile.spend(p, cost)
	h.upgrade = { startedAt = now, duration = Levels.auraTime(target) * 60, level = target, cost = cost }
	return nil
end

-- Speed-ups --------------------------------------------------------------------------------

-- Uses one speed-up item on a ship's upgrade ("ship"), an aura hull ("hull"), or the
-- current craft in a queue ("queue").
function Profile.speedUp(
	p: Profile,
	target: string,
	id: string,
	hull: number?,
	minutes: number,
	now: number
): string?
	local key = tostring(minutes)
	if (p.items.speedup[key] or 0) <= 0 then
		return "You don't have that speed-up"
	end
	local seconds = minutes * 60
	if target == "ship" then
		local s = p.ships[id]
		if not s or not s.upgrade then
			return "Nothing to speed up"
		end
		s.upgrade.startedAt -= seconds
	elseif target == "hull" then
		local s = p.ships[id]
		local h = s and s.hulls and hull and s.hulls[hull]
		if not h or not h.upgrade then
			return "Nothing to speed up"
		end
		h.upgrade.startedAt -= seconds
	elseif target == "queue" then
		local q = p.queues[id]
		if not q or #q.items == 0 then
			return "Nothing to speed up"
		end
		q.startedAt -= seconds
	else
		return "Nothing to speed up"
	end
	p.items.speedup[key] -= 1
	if p.items.speedup[key] <= 0 then
		p.items.speedup[key] = nil
	end
	Profile.settle(p, now)
	return nil
end

-- Uses a player shield item. Shields stack onto any shield already running.
function Profile.useShield(p: Profile, minutes: number, now: number): string?
	local key = tostring(minutes)
	if (p.items.shield[key] or 0) <= 0 then
		return "You don't have that shield"
	end
	p.items.shield[key] -= 1
	if p.items.shield[key] <= 0 then
		p.items.shield[key] = nil
	end
	p.shieldUntil = math.max(p.shieldUntil, now) + minutes * 60
	p.shieldKind = "item"
	return nil
end

function Profile.addItem(p: Profile, kind: string, minutes: number, count: number?)
	local bag = if kind == "shield" then p.items.shield else p.items.speedup
	local key = tostring(minutes)
	bag[key] = (bag[key] or 0) + (count or 1)
end

-- Any hostile move drops the player's shield.
function Profile.dropShield(p: Profile, now: number)
	if p.shieldUntil > now then
		p.shieldUntil = now
		p.shieldKind = nil
	end
end

-- Fleets and the ship inventory -----------------------------------------------------------

function Profile.hasMain(p: Profile, fid: string): boolean
	for _, s in Profile.fleetShips(p, fid) do
		if Ships.DEFS[s.kind].main then
			return true
		end
	end
	return false
end

-- Sends a fleet's remaining secondary ships to the inventory when its last main ship is gone.
-- Returns true when the fleet no longer exists.
function Profile.dissolveIfHeadless(p: Profile, fid: string): boolean
	if not p.fleets[fid] then
		return true
	end
	if Profile.hasMain(p, fid) then
		return false
	end
	for _, s in Profile.fleetShips(p, fid) do
		s.fleet = nil
	end
	p.fleets[fid] = nil
	return true
end

-- Moves a ship into a fleet (auto-placed) or to the inventory (toFleet = nil).
function Profile.moveShip(p: Profile, shipId: string, toFleet: string?): string?
	local s = p.ships[shipId]
	if not s then
		return "That ship is gone"
	end
	if s.fleet == toFleet then
		return nil
	end
	if toFleet == nil then
		if not Ships.DEFS[s.kind].main then
			s.fleet = nil
			return nil
		end
		return "Main ships always lead a fleet. Split it into its own fleet instead"
	end
	local target = p.fleets[toFleet]
	if not target then
		return "No such fleet"
	end
	local fleet = Profile.fleetOf(p, toFleet)
	if not Formation.autoPlace(fleet, s) then
		return "No room in that fleet"
	end
	local from = s.fleet
	s.fleet = toFleet
	if from then
		Profile.dissolveIfHeadless(p, from)
	end
	return nil
end

-- Starts a new fleet led by a main ship. Returns the new fleet id, or nil and a message.
-- The caller places it on the map next to the fleet it left (new fleets get 1 fold charge).
function Profile.split(p: Profile, mainShipId: string, now: number): (string?, string?)
	local s = p.ships[mainShipId]
	if not s then
		return nil, "That ship is gone"
	end
	if not Ships.DEFS[s.kind].main then
		return nil, "Only a main ship can lead a fleet"
	end
	if Profile.fleetCount(p) >= Profile.fleetCap(p) then
		return nil, `Fleet cap reached ({Profile.fleetCap(p)}). Upgrade the seed ship for more`
	end
	local n = p.nextId
	p.nextId += 1
	local fid = Profile.fleetIdFor(p, n)
	local count = Profile.fleetCount(p)
	p.fleets[fid] = { name = `Fleet {count + 1}`, autofill = true, cooldownUntil = 0, lastCombat = 0 }
	local from = s.fleet
	s.fleet = fid
	s.x, s.y, s.rot = 0, 0, 0
	Formation.autoPlace({ id = fid, ships = {} }, s)
	if from then
		Profile.dissolveIfHeadless(p, from)
	end
	local _ = now
	return fid, nil
end

-- Replaces a fleet's formation: { [shipId] = { x, y, rot } } for ships already in the fleet.
function Profile.setFormation(p: Profile, fid: string, layout: { [string]: { number } }): string?
	if not p.fleets[fid] then
		return "No such fleet"
	end
	local ships = Profile.fleetShips(p, fid)
	local trial: Fleet = { id = fid, ships = {} }
	for _, s in ships do
		local spot = layout[s.id]
		local copy = table.clone(s)
		if spot then
			copy.x, copy.y, copy.rot = spot[1], spot[2], spot[3] % 4
		end
		table.insert(trial.ships, copy)
	end
	local problem = Formation.problem(trial)
	if problem then
		return problem
	end
	for i, s in ships do
		local c = trial.ships[i]
		s.x, s.y, s.rot = c.x, c.y, c.rot
	end
	return nil
end

-- Stragglers fill empty spaces in fleets that have autofill on, Fleet 1 first.
function Profile.autofill(p: Profile)
	local loose = Profile.stragglers(p)
	if #loose == 0 then
		return
	end
	for _, fid in Profile.fleetIds(p) do
		local info = p.fleets[fid]
		if info.autofill then
			local fleet = Profile.fleetOf(p, fid)
			local i = 1
			while i <= #loose do
				local s = loose[i]
				if Formation.autoPlace(fleet, s) then
					s.fleet = fid
					table.insert(fleet.ships, s)
					table.remove(loose, i)
				else
					i += 1
				end
			end
		end
	end
end

-- Presets: save a fleet's formation by ship kind, then load it onto any fleet.
function Profile.savePreset(p: Profile, slot: number, fid: string): string?
	if slot < 1 or slot > Profile.PRESET_SLOTS then
		return "No such preset slot"
	end
	local spots = {}
	for _, s in Profile.fleetShips(p, fid) do
		table.insert(spots, { s.kind, s.x, s.y, s.rot })
	end
	p.presets[slot] = { name = (p.fleets[fid] and p.fleets[fid].name) or "Preset", spots = spots }
	return nil
end

function Profile.loadPreset(p: Profile, slot: number, fid: string): string?
	local preset = p.presets[slot]
	if not preset then
		return "That preset is empty"
	end
	local ships = Profile.fleetShips(p, fid)
	local used: { [Ship]: boolean } = {}
	local layout: { [string]: { number } } = {}
	for _, spot in preset.spots do
		for _, s in ships do
			if not used[s] and s.kind == spot[1] then
				used[s] = true
				layout[s.id] = { spot[2], spot[3], spot[4] }
				break
			end
		end
	end
	-- Ships the preset doesn't cover keep their spots; the result must still be legal.
	return Profile.setFormation(p, fid, layout)
end

-- Battles ----------------------------------------------------------------------------------

-- Applies a battle's after-state (fleet copies from Battle.simulate) to the player's ships.
-- Destroyed ships are removed. Returns the fleet ids that no longer exist.
function Profile.applyBattle(p: Profile, after: { Fleet }, now: number): { string }
	local gone = {}
	for _, f in after do
		local info = p.fleets[f.id]
		if info then
			info.lastCombat = now
			info.cooldownUntil = now + Combat.ENGAGE_COOLDOWN
			info.bombOffUntil = f.bombOffUntil
		end
		for _, copy in f.ships do
			local s = p.ships[copy.id]
			if s then
				if copy.hp <= 0 and s.kind ~= "seed" then
					p.ships[s.id] = nil
					p.queues[s.id] = nil
				else
					s.hp = math.max(0, copy.hp)
					s.sp = copy.sp
					s.hpAt = now
				end
			end
		end
		if Profile.dissolveIfHeadless(p, f.id) then
			table.insert(gone, f.id)
		end
	end
	return gone
end

-- After the seed ship falls: a 3-hour shield, resources cut to the floor, every straggler
-- destroyed. (Planets and the emergency fold are handled by the server.)
function Profile.seedDefeat(p: Profile, now: number)
	p.shieldUntil = math.max(p.shieldUntil, now + Combat.SEED_DEFEAT_SHIELD)
	p.shieldKind = "defeat"
	for i = 1, 4 do
		p.resources[i] = math.min(p.resources[i], Resources.DEFEAT_FLOOR[i])
	end
	for id, s in p.ships do
		if s.fleet == nil then
			p.ships[id] = nil
		end
	end
	table.clear(p.planets)
end

-- A side's capture limit (resources it can take in one attack).
function Profile.captureLimit(fleets: { Fleet }): number
	local total = 0
	for _, f in fleets do
		total += Formation.stats(f).capLimit
	end
	return total
end

-- Takes up to `limit` resources from `pot`, evenly across resources that have some.
function Profile.takeFrom(pot: Amounts, limit: number): Amounts
	local taken = { 0, 0, 0, 0 }
	local left = limit
	for _ = 1, 4 do
		local open = 0
		for i = 1, 4 do
			if pot[i] - taken[i] > 1e-9 then
				open += 1
			end
		end
		if open == 0 or left <= 1e-9 then
			break
		end
		local share = left / open
		for i = 1, 4 do
			local avail = pot[i] - taken[i]
			if avail > 1e-9 then
				local t = math.min(avail, share)
				taken[i] += t
				left -= t
			end
		end
	end
	for i = 1, 4 do
		taken[i] = math.floor(taken[i])
	end
	return taken
end

Profile.INBOX_MAX = 50

-- Adds a report or message to the top of the inbox, dropping the oldest past the limit.
function Profile.addToInbox(p: Profile, entry: { [string]: any })
	table.insert(p.inbox, 1, entry)
	while #p.inbox > Profile.INBOX_MAX do
		table.remove(p.inbox)
	end
end

-- Adds to a running total in the player's stats (wins, captures and so on).
function Profile.count(p: Profile, key: string, by: number?)
	p.stats[key] = (p.stats[key] or 0) + (by or 1)
end

-- What upgrades and crafts cost, for the phone's menus.
function Profile.costText(cost: Amounts): string
	return costText(cost)
end

function Profile.pendingLevel(s: Ship): number
	return pendingLevel(s)
end

return Profile
