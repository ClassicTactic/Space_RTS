--!strict
-- Transmissions (mail-style messages between players), player profiles, friends, blocks
-- and fleet names. Every text a player writes for others goes through Roblox's filter.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))
local Formation = (require :: any)(Rules:WaitForChild("Formation"))
local Config = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Social"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local Combat = require(script.Parent.Combat)
local Filter = require(script.Parent.Parent.Lib.Filter)

local Social = {}

-- Guilds fill this in: the guild name and tag of a guild id.
Social.guildLabel = nil :: ((guildId: string) -> (string?, string?))?

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- Damage per second of all of a player's fleets ("player power").
function Social.power(p: any): number
	local total = 0
	for fid in p.fleets do
		local stats = Formation.stats(ProfileRules.fleetOf(p, fid))
		total += Formation.damageAt(stats, 1)
	end
	return math.floor(total)
end

-- Sends a transmission. Blocked senders are told it was sent, but it never arrives (the
-- server holding the receiver drops it).
function Social.send(fromId: number, fromName: string, toId: number, subject: string, body: string)
	Combat.deliver(toId, {
		kind = "message",
		at = Galaxy.now(),
		from = fromName,
		fromId = fromId,
		subject = subject,
		text = body,
	})
end

local function onTransmit(player: Player, toId: number, subject: string, body: string)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	if toId == player.UserId or toId <= 0 then
		Net.fail("Pick another player")
	end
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
	Social.send(player.UserId, p.name, toId, fs :: string, fb :: string)
	return true
end

-- A player's public profile: name, guild, seed ship level, planets held, accolades, power,
-- and (if given) the fleet that was tapped.
local function onViewProfile(player: Player, userId: number, fleetId: string?)
	if userId <= 0 then
		Net.fail("Raiders have no profile")
	end
	local view: { [string]: any } = { userId = userId }
	local p = PlayerData.get(userId)
	local remote = Combat.remote
	local info = if not p and remote then remote.info(userId) else nil
	if p then
		view.name = p.name
		view.guild = p.guild
		view.seedLevel = ProfileRules.seedLevel(p)
		view.planets = #p.planets
		view.accolades = p.accolades or {}
		view.stats = p.stats
		view.power = Social.power(p)
	elseif info then
		view.name = info.name
		view.guild = info.guild
		view.seedLevel = info.seedLevel
		view.planets = info.planets
		view.accolades = info.accolades or {}
		view.stats = info.stats
	else
		local saved = PlayerData.peek(userId)
		if not saved then
			Net.fail("No profile found")
		end
		view.name = saved.name
		view.guild = saved.guild
		view.seedLevel = ProfileRules.seedLevel(saved)
		view.planets = #(saved.planets or {})
		view.accolades = saved.accolades or {}
		view.stats = saved.stats
		view.power = Social.power(saved)
	end
	local label = Social.guildLabel
	if view.guild and label then
		view.guildName, view.guildTag = label(view.guild)
	end
	if fleetId then
		local f = Galaxy.fleets[fleetId]
		if f and f.owner == userId then
			local kinds = {}
			local ships = nil
			if p then
				ships = ProfileRules.fleetShips(p, fleetId)
			elseif info and info.fleets and info.fleets[fleetId] then
				ships = info.fleets[fleetId].ships
			end
			for _, s in ships or {} do
				kinds[s.kind] = (kinds[s.kind] or 0) + 1
			end
			view.fleet = { id = fleetId, name = f.name, ships = kinds }
		end
	end
	local me = PlayerData.get(player.UserId)
	if me then
		view.isFriend = me.friends[tostring(userId)] ~= nil
		view.isBlocked = me.blocked[tostring(userId)] ~= nil
	end
	return view
end

local function nameOf(userId: number): string?
	local p = PlayerData.get(userId)
	if p then
		return p.name
	end
	local remote = Combat.remote
	local info = remote and remote.info(userId)
	if info and info.name then
		return info.name
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	return if ok then name else nil
end

local function onSetFriend(player: Player, userId: number, on: boolean)
	local p = PlayerData.get(player.UserId)
	if not p or userId == player.UserId or userId <= 0 then
		Net.fail("Pick another player")
	end
	local key = tostring(userId)
	if on then
		if count(p.friends) >= Config.FRIENDS_MAX then
			Net.fail(`Your friends list is full ({Config.FRIENDS_MAX})`)
		end
		local name = nameOf(userId)
		if not name then
			Net.fail("No player found")
		end
		p.friends[key] = name
		p.blocked[key] = nil
	else
		p.friends[key] = nil
	end
	PlayerData.changed(player.UserId)
	return true
end

local function onSetBlocked(player: Player, userId: number, on: boolean)
	local p = PlayerData.get(player.UserId)
	if not p or userId == player.UserId or userId <= 0 then
		Net.fail("Pick another player")
	end
	local key = tostring(userId)
	if on then
		if count(p.blocked) >= Config.BLOCKED_MAX then
			Net.fail(`Your blocked list is full ({Config.BLOCKED_MAX})`)
		end
		p.blocked[key] = nameOf(userId) or "Player"
		p.friends[key] = nil
	else
		p.blocked[key] = nil
	end
	PlayerData.changed(player.UserId)
	return true
end

-- Friends with whether they're playing in this galaxy right now.
local function onFriends(player: Player)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	local out = {}
	for k, name in p.friends do
		local id = tonumber(k) :: number
		local here = Players:GetPlayerByUserId(id) ~= nil
		table.insert(out, {
			userId = id,
			name = name,
			online = here or PlayerData.elsewhere(id),
		})
	end
	table.sort(out, function(a, b)
		if a.online ~= b.online then
			return a.online
		end
		return a.name < b.name
	end)
	local blocked = {}
	for k, name in p.blocked do
		table.insert(blocked, { userId = tonumber(k), name = name })
	end
	return { friends = out, blocked = blocked }
end

local function onRenameFleet(player: Player, fleetId: string, name: string)
	local p = PlayerData.get(player.UserId)
	if not p or not p.fleets[fleetId] then
		Net.fail("That isn't your fleet")
	end
	local t = Filter.tidy(name, Config.FLEET_NAME_MAX)
	if not t then
		Net.fail("Give the fleet a name")
	end
	local filtered = Filter.forEveryone(t :: string, player.UserId)
	if not filtered then
		Net.fail("Couldn't check that name. Try again in a moment")
	end
	p.fleets[fleetId].name = filtered
	local f = Galaxy.fleets[fleetId]
	if f then
		f.name = filtered :: string
		Galaxy.fleetChanged(f)
	end
	PlayerData.changed(player.UserId)
	return filtered
end

function Social.init()
	Net.on("transmit", onTransmit)
	Net.on("viewProfile", onViewProfile)
	Net.on("setFriend", onSetFriend)
	Net.on("setBlocked", onSetBlocked)
	Net.on("friends", onFriends)
	Net.on("renameFleet", onRenameFleet)
end

return Social
