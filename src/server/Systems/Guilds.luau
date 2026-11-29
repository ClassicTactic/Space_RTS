--!strict
-- Guilds: up to 100 players with a leader and up to 5 officers, a 12-character name and a
-- 3-letter tag shown on the map. Members chat, send each other resources from fleet to
-- fleet, and share guild planets. Officers invite, remove members, mark home and target
-- planets and send one transmission to every member.
--
-- Guild records live in a DataStore (every server of the galaxy reads the same record);
-- chat lives in a MemoryStore. Changes are announced over MessagingService so every server
-- refreshes its copy and tells its online members.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local MessagingService = game:GetService("MessagingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local SocialRules = (require :: any)(Rules:WaitForChild("Social"))
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))
local EconomyRules = (require :: any)(Rules:WaitForChild("Economy"))
local Grid = (require :: any)(Rules:WaitForChild("Grid"))
local Config = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Social"))
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local Combat = require(script.Parent.Combat)
local Capture = require(script.Parent.Capture)
local Economy = require(script.Parent.Economy)
local Social = require(script.Parent.Social)
local Notify = require(script.Parent.Notify)
local Store = require(script.Parent.Parent.Lib.Store)
local Filter = require(script.Parent.Parent.Lib.Filter)

local Guilds = {}

Guilds.STORE = "SeedWarGuilds"
Guilds.TOPIC = "SeedWarGuilds"
Guilds.CACHE = 20 -- seconds a guild record is trusted without re-reading
Guilds.INVITES_MAX = 50

local job = if game.JobId ~= "" then game.JobId else "studio"
local cache: { [string]: { at: number, rec: any } } = {}
local chatMap: MemoryStoreHashMap? = nil
local localChat: { [string]: { any } } = {} -- fallback when MemoryStores are unavailable
local guildPlanets: { number } = {} -- planets that need a guild to hold

local function galaxyOf(p: any): number
	return p.galaxy or Galaxy.id
end

local function indexKey(galaxy: number): string
	return `index_{galaxy}`
end

local function recKey(gid: string): string
	return `g_{gid}`
end

-- The guild record, from a short cache or the store.
function Guilds.get(gid: string?, fresh: boolean?): any?
	if not gid then
		return nil
	end
	local hit = cache[gid]
	if hit and not fresh and os.clock() - hit.at < Guilds.CACHE then
		return hit.rec
	end
	local ok, rec = Store.get(Guilds.STORE, recKey(gid))
	if ok then
		cache[gid] = { at = os.clock(), rec = rec }
		return rec
	end
	return if hit then hit.rec else nil
end

function Guilds.tagOf(gid: string): string?
	local rec = Guilds.get(gid)
	return if rec then rec.tag else nil
end

-- Changes a guild record. `fn` changes the record in place, or returns a reason to refuse.
-- Fails the request with that reason.
local function mutate(gid: string, fn: (rec: any) -> string?): any
	local problem: string? = nil
	local ok, rec = Store.update(Guilds.STORE, recKey(gid), function(old)
		if type(old) ~= "table" then
			problem = "That guild no longer exists"
			return nil
		end
		problem = fn(old)
		if problem then
			return nil
		end
		return old
	end)
	if problem then
		Net.fail(problem)
	end
	if not ok or not rec then
		Net.fail("Couldn't reach the guild records. Try again in a moment")
	end
	cache[gid] = { at = os.clock(), rec = rec }
	return rec
end

local function updateIndex(galaxy: number, fn: (index: any) -> string?): string?
	local problem: string? = nil
	Store.update(Guilds.STORE, indexKey(galaxy), function(old)
		local index = if type(old) == "table" then old else { byName = {}, byTag = {}, list = {} }
		problem = fn(index)
		if problem then
			return nil
		end
		return index
	end)
	return problem
end

local function summary(rec: any): any
	return {
		name = rec.name,
		tag = rec.tag,
		members = SocialRules.memberCount(rec),
		open = rec.open,
		power = math.floor(SocialRules.guildPower(rec)),
	}
end

local function refreshIndexEntry(rec: any)
	task.spawn(updateIndex, rec.galaxy, function(index)
		if SocialRules.memberCount(rec) == 0 then
			index.list[rec.id] = nil
			index.byName[string.lower(rec.name)] = nil
			index.byTag[rec.tag] = nil
		else
			index.list[rec.id] = summary(rec)
		end
		return nil
	end)
end

-- Tells this server's online members, and every other server, that a guild changed.
local function pushToMembers(gid: string, kind: string, data: any)
	local rec = Guilds.get(gid)
	if not rec then
		return
	end
	for k in rec.members do
		local player = Players:GetPlayerByUserId(tonumber(k) :: number)
		if player then
			Net.push(player, kind, data)
		end
	end
end

local function announce(gid: string, chat: any?)
	pushToMembers(gid, if chat then NetDefs.PUSHES.chat else NetDefs.PUSHES.guild, chat or { id = gid })
	local body: { [string]: any } = { g = gid, s = job }
	if chat and #HttpService:JSONEncode(chat) < 800 then
		body.c = chat
	end
	pcall(function()
		MessagingService:PublishAsync(Guilds.TOPIC, body)
	end)
end

local function onAnnounce(packet: any)
	local data = packet.Data
	if type(data) ~= "table" or data.s == job or type(data.g) ~= "string" then
		return
	end
	cache[data.g] = nil
	if data.c then
		pushToMembers(data.g, NetDefs.PUSHES.chat, data.c)
	else
		pushToMembers(data.g, NetDefs.PUSHES.guild, { id = data.g })
	end
end

-- Sets a fleet tag on the map for all of a player's fleets.
local function tagFleets(userId: number, gid: string?)
	local tag = if gid then Guilds.tagOf(gid) else nil
	for _, f in Galaxy.fleetsOf(userId) do
		if f.guild ~= gid or f.tag ~= tag then
			f.guild = gid
			f.tag = tag
			Galaxy.fleetChanged(f)
		end
	end
end

-- Puts a player in a guild (or out, with nil), wherever their profile is held. A player
-- whose profile isn't loaded anywhere is fixed when they next load (see reconcile).
local function setGuildOf(userId: number, gid: string?)
	local p = PlayerData.get(userId)
	if p then
		p.guild = gid
		tagFleets(userId, gid)
		PlayerData.changed(userId)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			Net.push(player, NetDefs.PUSHES.guild, { id = gid })
		end
		return
	end
	local remote = Combat.remote
	if remote and PlayerData.elsewhere(userId) then
		remote.send(userId, { kind = "guild", guild = gid or false })
	end
end

-- A loaded profile's guild must match the guild records.
local function reconcile(userId: number)
	local p = PlayerData.get(userId)
	if not p then
		return
	end
	if p.guild then
		local rec = Guilds.get(p.guild, true)
		if not rec or not rec.members[tostring(userId)] then
			p.guild = nil
			PlayerData.changed(userId)
		end
	end
	tagFleets(userId, p.guild)
end

local function me(player: Player): any
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	return p
end

local function myGuild(player: Player): (any, any, any)
	local p = me(player)
	if not p.guild then
		Net.fail("You're not in a guild")
	end
	local rec = Guilds.get(p.guild)
	if not rec or not rec.members[tostring(player.UserId)] then
		Net.fail("You're not in a guild")
	end
	return p, rec, rec.members[tostring(player.UserId)]
end

local function need(member: any, tool: string)
	if not SocialRules.can(member.rank, tool) then
		Net.fail(
			if Config.CAN[tool] == "leader"
				then "Only the leader can do that"
				else "Only officers can do that"
		)
	end
end

-- Requests.

local function onCreate(player: Player, name: string, tag: string)
	local p = me(player)
	if p.guild then
		Net.fail("Leave your guild first")
	end
	local n = Filter.tidy(name, Config.NAME_MAX)
	local problem = if n then SocialRules.nameProblem(n) else "Give the guild a name"
	if problem then
		Net.fail(problem)
	end
	local t = SocialRules.cleanTag(tag)
	if not t then
		Net.fail("Tags are 3 letters or digits")
	end
	local fn = Filter.forEveryone(n :: string, player.UserId)
	local ft = Filter.forEveryone(t :: string, player.UserId)
	if not fn or not ft then
		Net.fail("Couldn't check that name. Try again in a moment")
	end
	if fn ~= n or ft ~= t then
		Net.fail("That name or tag isn't allowed")
	end
	local galaxy = galaxyOf(p)
	local gid = `{galaxy}-{string.sub(string.gsub(HttpService:GenerateGUID(false), "-", ""), 1, 10)}`
	local now = Galaxy.now()
	local rec = {
		id = gid,
		galaxy = galaxy,
		name = n,
		tag = t,
		leader = player.UserId,
		open = true,
		created = now,
		members = {
			[tostring(player.UserId)] = {
				name = p.name,
				rank = "leader",
				power = Social.power(p),
				joined = now,
			},
		},
		invites = {},
		homes = {},
		targets = {},
	}
	local taken = updateIndex(galaxy, function(index)
		if index.byName[string.lower(n :: string)] then
			return "That name is taken in this galaxy"
		end
		if index.byTag[t] then
			return "That tag is taken in this galaxy"
		end
		index.byName[string.lower(n :: string)] = gid
		index.byTag[t] = gid
		index.list[gid] = summary(rec)
		return nil
	end)
	if taken then
		Net.fail(taken)
	end
	local ok = Store.update(Guilds.STORE, recKey(gid), function()
		return rec
	end)
	if not ok then
		Net.fail("Couldn't create the guild. Try again in a moment")
	end
	cache[gid] = { at = os.clock(), rec = rec }
	setGuildOf(player.UserId, gid)
	return gid
end

local function onList(player: Player)
	local p = me(player)
	local ok, index = Store.get(Guilds.STORE, indexKey(galaxyOf(p)))
	local out = {}
	if ok and type(index) == "table" then
		for gid, s in index.list do
			local entry = table.clone(s)
			entry.id = gid
			table.insert(out, entry)
		end
	end
	table.sort(out, function(a, b)
		if a.power ~= b.power then
			return a.power > b.power
		end
		return a.name < b.name
	end)
	while #out > 50 do
		table.remove(out)
	end
	return out
end

local function readChat(gid: string): { any }
	local m = chatMap
	if m then
		local ok, list = pcall(function()
			return m:GetAsync(gid)
		end)
		if ok then
			return list or {}
		end
	end
	return localChat[gid] or {}
end

local function onInfo(player: Player)
	local p = me(player)
	if not p.guild then
		return { none = true }
	end
	local rec = Guilds.get(p.guild, true)
	if not rec or not rec.members[tostring(player.UserId)] then
		reconcile(player.UserId)
		return { none = true }
	end
	local members = SocialRules.sortedMembers(rec, function(userId)
		return Players:GetPlayerByUserId(userId) ~= nil or PlayerData.elsewhere(userId)
	end)
	local function marks(t: { [string]: boolean }): { any }
		local out = {}
		for k in t do
			local planet = Galaxy.planet(tonumber(k) :: number)
			if planet then
				local s = Galaxy.planets[planet.id]
				table.insert(out, {
					id = planet.id,
					x = planet.x,
					y = planet.y,
					layer = planet.layer,
					ownerName = s and s.ownerName,
				})
			end
		end
		return out
	end
	return {
		id = rec.id,
		name = rec.name,
		tag = rec.tag,
		open = rec.open,
		power = math.floor(SocialRules.guildPower(rec)),
		myRank = rec.members[tostring(player.UserId)].rank,
		members = members,
		homes = marks(rec.homes),
		targets = marks(rec.targets),
		chat = readChat(rec.id),
	}
end

local function onJoin(player: Player, gid: string)
	local p = me(player)
	if p.guild then
		Net.fail("Leave your guild first")
	end
	local key = tostring(player.UserId)
	local rec = mutate(gid, function(r)
		if r.galaxy ~= galaxyOf(p) then
			return "That guild is in another galaxy"
		end
		if not r.open and not r.invites[key] then
			return "That guild is invite only"
		end
		if SocialRules.memberCount(r) >= Config.GUILD_MAX then
			return `That guild is full ({Config.GUILD_MAX} players)`
		end
		r.invites[key] = nil
		r.members[key] = { name = p.name, rank = "member", power = Social.power(p), joined = Galaxy.now() }
		return nil
	end)
	setGuildOf(player.UserId, gid)
	refreshIndexEntry(rec)
	announce(gid)
	return true
end

local function onLeave(player: Player)
	local p = me(player)
	local gid = p.guild
	if not gid then
		Net.fail("You're not in a guild")
	end
	local rec = mutate(gid, function(r)
		SocialRules.removeMember(r, player.UserId)
		return nil
	end)
	setGuildOf(player.UserId, nil)
	refreshIndexEntry(rec)
	if SocialRules.memberCount(rec) > 0 then
		announce(gid)
	end
	return true
end

local function onInvite(player: Player, userId: number)
	local p, rec, m = myGuild(player)
	need(m, "invite")
	if rec.members[tostring(userId)] then
		Net.fail("Already a member")
	end
	mutate(rec.id, function(r)
		local n = 0
		for k, at in r.invites do
			n += 1
			if Galaxy.now() - at > 7 * 86400 then
				r.invites[k] = nil
			end
		end
		if n >= Guilds.INVITES_MAX then
			return "Too many open invites"
		end
		r.invites[tostring(userId)] = Galaxy.now()
		return nil
	end)
	Social.send(
		player.UserId,
		p.name,
		userId,
		`Guild invite: [{rec.tag}] {rec.name}`,
		`{p.name} invited you to join [{rec.tag}] {rec.name}. Open Guild to accept.`
	)
	return true
end

local function onKick(player: Player, userId: number)
	local p, rec = myGuild(player)
	local problem = SocialRules.kickProblem(rec, player.UserId, userId)
	if problem then
		Net.fail(problem)
	end
	local after = mutate(rec.id, function(r)
		local again = SocialRules.kickProblem(r, player.UserId, userId)
		if again then
			return again
		end
		SocialRules.removeMember(r, userId)
		return nil
	end)
	setGuildOf(userId, nil)
	refreshIndexEntry(after)
	announce(rec.id)
	Social.send(
		player.UserId,
		p.name,
		userId,
		`Removed from [{rec.tag}]`,
		`{p.name} removed you from {rec.name}.`
	)
	return true
end

local function onRank(player: Player, userId: number, rank: string)
	local _, rec = myGuild(player)
	local problem = SocialRules.rankProblem(rec, player.UserId, userId, rank)
	if problem then
		Net.fail(problem)
	end
	mutate(rec.id, function(r)
		local again = SocialRules.rankProblem(r, player.UserId, userId, rank)
		if again then
			return again
		end
		SocialRules.setRank(r, player.UserId, userId, rank)
		return nil
	end)
	announce(rec.id)
	return true
end

local function onMark(player: Player, planetId: number, what: string)
	local _, rec, m = myGuild(player)
	need(m, "mark")
	local planet = Galaxy.planet(planetId)
	local s = Galaxy.planets[planetId]
	if not planet or not s then
		Net.fail("No such planet")
	end
	if what == "home" and s.guild ~= rec.id then
		Net.fail("Home planets must be held by the guild")
	end
	if what == "target" and s.guild == rec.id then
		Net.fail("That planet is already the guild's")
	end
	if what ~= "home" and what ~= "target" and what ~= "none" then
		Net.fail("Pick home, target or none")
	end
	mutate(rec.id, function(r)
		local key = tostring(planetId)
		r.homes[key] = nil
		r.targets[key] = nil
		if what ~= "none" then
			local list = if what == "home" then r.homes else r.targets
			local n = 0
			for _ in list do
				n += 1
			end
			if n >= Config.MARKS_MAX then
				return `At most {Config.MARKS_MAX} marked planets of each kind`
			end
			list[key] = true
		end
		return nil
	end)
	announce(rec.id)
	return true
end

local function onChat(player: Player, text: string)
	local p, rec = myGuild(player)
	local t = Filter.tidy(text, Config.CHAT_MAX)
	if not t then
		Net.fail("Write something first")
	end
	local filtered = Filter.forEveryone(t :: string, player.UserId)
	if not filtered then
		Net.fail("Couldn't check that message. Try again in a moment")
	end
	local msg = {
		g = rec.id,
		from = p.name,
		fromId = player.UserId,
		text = filtered,
		at = Galaxy.now(),
		coords = SocialRules.coordinates(filtered :: string),
	}
	local m = chatMap
	local stored = false
	if m then
		stored = pcall(function()
			m:UpdateAsync(rec.id, function(old)
				local list = old or {}
				table.insert(list, msg)
				while #list > Config.CHAT_KEEP do
					table.remove(list, 1)
				end
				return list
			end, 30 * 24 * 3600)
		end)
	end
	if not stored then
		local list = localChat[rec.id] or {}
		localChat[rec.id] = list
		table.insert(list, msg)
		while #list > Config.CHAT_KEEP do
			table.remove(list, 1)
		end
	end
	announce(rec.id, msg)
	-- @mentions: a short alert to the members named.
	for _, name in SocialRules.mentions(filtered :: string) do
		for k, member in rec.members do
			if string.lower(member.name) == string.lower(name) then
				local id = tonumber(k) :: number
				PlayerData.toast(id, `{p.name} mentioned you in guild chat`)
				if not PlayerData.isOnline(id) and not PlayerData.elsewhere(id) then
					Notify.queue(id, "mention", Galaxy.now(), { name = p.name })
				end
			end
		end
	end
	return true
end

local function onBroadcast(player: Player, subject: string, body: string)
	local p, rec, m = myGuild(player)
	need(m, "broadcast")
	local s = Filter.tidy(subject, Config.SUBJECT_MAX)
	local b = Filter.tidyBody(body, Config.BODY_MAX)
	if not s or not b then
		Net.fail("Write a subject and a message")
	end
	local fs = Filter.forEveryone(s :: string, player.UserId)
	local fb = Filter.forEveryone(b :: string, player.UserId)
	if not fs or not fb then
		Net.fail("Couldn't check that message. Try again in a moment")
	end
	task.spawn(function()
		for k in rec.members do
			local id = tonumber(k) :: number
			if id ~= player.UserId then
				Social.send(player.UserId, `{p.name} [{rec.tag}]`, id, fs :: string, fb :: string)
				task.wait(0.2)
			end
		end
	end)
	return true
end

local function onOpen(player: Player, open: boolean)
	local _, rec, m = myGuild(player)
	need(m, "settings")
	local after = mutate(rec.id, function(r)
		r.open = open
		return nil
	end)
	refreshIndexEntry(after)
	announce(rec.id)
	return true
end

-- Resource transport between members, fleet to fleet. No cap and no cooldown for the
-- sender; each player can receive once every 5 minutes. Works with a shield up.
local function onTransport(player: Player, fromId: string, toId: string, amounts: { number })
	local p, rec = myGuild(player)
	local from = Galaxy.fleets[fromId]
	local to = Galaxy.fleets[toId]
	if not from or from.owner ~= player.UserId or from.kind ~= "player" then
		Net.fail("That isn't your fleet")
	end
	if not to or to.kind ~= "player" or to.owner == player.UserId then
		Net.fail("Pick a guild mate's fleet")
	end
	if not rec.members[tostring(to.owner)] then
		Net.fail("They're not in your guild")
	end
	if not Grid.edgeTouching(from.x, from.y, to.x, to.y) or from.move or to.move then
		Net.fail("Your fleet must be stopped next to theirs")
	end
	local now = Galaxy.now()
	local receiver = PlayerData.get(to.owner)
	local remote = if receiver then nil else Combat.remote
	local info = if remote and PlayerData.elsewhere(to.owner) then remote.info(to.owner) else nil
	if not receiver and not info then
		receiver = PlayerData.ensure(to.owner)
	end
	local last = if receiver then receiver.receivedAt else (info and info.receivedAt)
	local wait = SocialRules.transportWait(last, now)
	if wait > 0 then
		Net.fail(`They can receive again in {math.ceil(wait / 60)} min`)
	end
	Economy.settle(p, now)
	local give = SocialRules.transferAmounts(amounts, p.resources)
	if not give then
		Net.fail("Choose how much to send")
	end
	ProfileRules.spend(p, give)
	PlayerData.changed(p.userId)
	local note = `{p.name} sent you resources`
	if receiver then
		Economy.settle(receiver, now)
		ProfileRules.gain(receiver, give)
		receiver.receivedAt = now
		PlayerData.changed(receiver.userId)
		PlayerData.toast(receiver.userId, note)
	elseif remote then
		remote.send(to.owner, { kind = "gain", amount = give, note = note })
	end
	return give
end

-- Takes a player out of a guild outside of a request (account deletion).
function Guilds.drop(userId: number, gid: string)
	pcall(function()
		local rec = mutate(gid, function(r)
			SocialRules.removeMember(r, userId)
			return nil
		end)
		refreshIndexEntry(rec)
		if SocialRules.memberCount(rec) > 0 then
			announce(gid)
		end
	end)
end

-- Guild planets pay every member with a fleet on a contact tile the planet's full rate.
local function guildIncome(p: any): { number }
	local total = { 0, 0, 0, 0 }
	if not p.guild then
		return total
	end
	local onContact: { [number]: boolean } = {}
	for _, f in Galaxy.fleetsOf(p.userId) do
		local id = Galaxy.contactPlanet(f.x, f.y)
		if id then
			onContact[id] = true
		end
	end
	for _, id in guildPlanets do
		local s = Galaxy.planets[id]
		if s and s.guild == p.guild and onContact[id] then
			local y = EconomyRules.yields(Galaxy.planet(id).output, Galaxy.planetHarass(id))
			for i = 1, 4 do
				total[i] += y[i]
			end
		end
	end
	return total
end

function Guilds.init()
	local ok, m = pcall(MemoryStoreService.GetHashMap, MemoryStoreService, "SeedWarGuildChat")
	if ok then
		chatMap = m
	end
	Social.guildLabel = function(gid: string)
		local rec = Guilds.get(gid)
		if rec then
			return rec.name, rec.tag
		end
		return nil, nil
	end
	PlayerData.guildTag = Guilds.tagOf
	Capture.canTakeGuildPlanet = function(p: any): boolean
		return p.guild ~= nil
	end
	table.insert(Economy.extraIncome, guildIncome)
	Combat.guildChanged = function(userId: number, msg: { [string]: any })
		setGuildOf(userId, if msg.guild then msg.guild else nil)
	end
	PlayerData.loaded:connect(function(userId: number)
		task.spawn(reconcile, userId)
	end)
	PlayerData.released:connect(function(userId: number)
		-- Keep the member's power on the guild list up to date when they leave.
		local p = PlayerData.peek(userId)
		local gid = p and p.guild
		if not gid then
			return
		end
		task.spawn(function()
			pcall(Store.update, Guilds.STORE, recKey(gid), function(rec)
				local member = type(rec) == "table" and rec.members[tostring(userId)]
				if not member then
					return nil
				end
				member.power = Social.power(p)
				member.name = p.name
				return rec
			end)
		end)
	end)
	Galaxy.whenLoaded(function()
		table.clear(guildPlanets)
		for _, planet in Galaxy.map.planets do
			if planet.needsGuild then
				table.insert(guildPlanets, planet.id)
			end
		end
	end)
	Net.on("guildCreate", onCreate)
	Net.on("guildList", onList)
	Net.on("guildInfo", onInfo)
	Net.on("guildJoin", onJoin)
	Net.on("guildLeave", onLeave)
	Net.on("guildInvite", onInvite)
	Net.on("guildKick", onKick)
	Net.on("guildRank", onRank)
	Net.on("guildMark", onMark)
	Net.on("guildChat", onChat)
	Net.on("guildBroadcast", onBroadcast)
	Net.on("guildOpen", onOpen)
	Net.on("transport", onTransport)
end

function Guilds.start()
	local ok, err = pcall(function()
		MessagingService:SubscribeAsync(Guilds.TOPIC, onAnnounce)
	end)
	if not ok then
		warn(`[Guilds] no cross-server guild updates: {err}`)
	end
end

return Guilds
