--!strict
-- In-game support tickets and account deletion. Source: GDD "Player Support".
--
-- Tickets come under four headers (player report, system report, feature request, account
-- deletion). Each one also records the player id, galaxy, device, app version and time.
-- They're kept in a DataStore with a time-ordered index; admins (the game's creator and the
-- user ids in the workspace attribute "Admins") read and answer them from the Support sheet,
-- and answers arrive as transmissions.
--
-- Account deletion has a 24-hour grace period (the GDD left it open; this lets a mistake be
-- undone). When it's due, the player's fleets and planets leave the map, they leave their
-- guild, and their saved profile is deleted. Rejoining starts a new account in a new galaxy.

local HttpService = game:GetService("HttpService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local PvE = require(script.Parent.PvE)
local Combat = require(script.Parent.Combat)
local Guilds = require(script.Parent.Guilds)
local Store = require(script.Parent.Parent.Lib.Store)

local Support = {}

Support.STORE = "SeedWarTickets"
Support.VERSION = "0.7.0"
Support.PER_DAY = 3
Support.FIELD_MAX = 1000
Support.DELETE_GRACE = 24 * 3600

Support.TYPES = {
	player = { "Reported player name", "Reason", "Evidence (e.g. a transmission)" },
	system = { "What happened", "Where", "Screenshot link (optional)" },
	feature = { "Idea", "Why it matters" },
}

local index: OrderedDataStore? = nil
local deletions: OrderedDataStore? = nil

local function isAdmin(player: Player): boolean
	if player.UserId == game.CreatorId then
		return true
	end
	local list = workspace:GetAttribute("Admins")
	if type(list) == "string" then
		for id in string.gmatch(list, "%d+") do
			if tonumber(id) == player.UserId then
				return true
			end
		end
	end
	return false
end

local function clip(v: any): string
	if type(v) ~= "string" then
		return ""
	end
	if #v > Support.FIELD_MAX then
		return string.sub(v, 1, Support.FIELD_MAX)
	end
	return v
end

local function onTicket(player: Player, kind: string, fields: { any }, device: string?)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	local labels = Support.TYPES[kind]
	if not labels then
		Net.fail("Pick a ticket type")
	end
	local now = Galaxy.now()
	local today = math.floor(now / 86400)
	local key = `tickets{today}`
	if (p.stats[key] or 0) >= Support.PER_DAY then
		Net.fail(`You can send {Support.PER_DAY} tickets a day`)
	end
	local answers = {}
	local any = false
	for i, label in labels do
		local v = clip(fields[i])
		answers[label] = v
		any = any or v ~= ""
	end
	if not any then
		Net.fail("Fill in the ticket first")
	end
	local id = string.sub(string.gsub(HttpService:GenerateGUID(false), "-", ""), 1, 12)
	local ticket = {
		id = id,
		kind = kind,
		userId = player.UserId,
		name = p.name,
		galaxy = p.galaxy or Galaxy.id,
		device = clip(device),
		version = Support.VERSION,
		at = now,
		fields = answers,
		status = "open",
	}
	local ok = Store.update(Support.STORE, `t_{id}`, function()
		return ticket
	end)
	if not ok then
		Net.fail("Couldn't send the ticket. Try again in a moment")
	end
	local idx = index
	if idx then
		pcall(function()
			idx:SetAsync(id, math.floor(now))
		end)
	end
	-- Old daily counters go away.
	for k in p.stats do
		if string.sub(k, 1, 7) == "tickets" and k ~= key then
			p.stats[k] = nil
		end
	end
	p.stats[key] = (p.stats[key] or 0) + 1
	PlayerData.changed(player.UserId)
	return id
end

-- Account deletion.

local function onRequestDelete(player: Player)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	local now = Galaxy.now()
	if p.deleteAt > 0 then
		return p.deleteAt
	end
	p.deleteAt = now + Support.DELETE_GRACE
	PlayerData.changed(player.UserId)
	PlayerData.save(player.UserId, false)
	local d = deletions
	if d then
		pcall(function()
			d:SetAsync(tostring(player.UserId), math.floor(p.deleteAt))
		end)
	end
	Combat.deliver(player.UserId, {
		kind = "message",
		at = now,
		from = "Seed War support",
		subject = "Account deletion requested",
		text = "Your account will be deleted in 24 hours. Until then you can cancel it from Support.",
	})
	return p.deleteAt
end

local function onCancelDelete(player: Player)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	p.deleteAt = 0
	PlayerData.changed(player.UserId)
	local d = deletions
	if d then
		pcall(function()
			d:RemoveAsync(tostring(player.UserId))
		end)
	end
	return true
end

-- Removes everything a player has in this galaxy, then deletes their saved profile.
function Support.erase(userId: number)
	local p = PlayerData.ensure(userId)
	if not p then
		return false
	end
	if p.guild then
		Guilds.drop(userId, p.guild)
	end
	for _, f in Galaxy.fleetsOf(userId) do
		Galaxy.remove(f.id)
	end
	for _, id in p.planets do
		local s = Galaxy.planets[id]
		if s and s.owner == userId then
			s.owner = nil
			s.ownerName = nil
			s.guild = nil
			Galaxy.planetChanged(id)
			PvE.planetFreed(id)
		end
	end
	local player = Players:GetPlayerByUserId(userId)
	local ok = PlayerData.erase(userId)
	local d = deletions
	if ok and d then
		pcall(function()
			d:RemoveAsync(tostring(userId))
		end)
	end
	if player then
		player:Kick("Your Seed War account has been deleted. Rejoin to start again in a new galaxy.")
	end
	return ok
end

local function sweep()
	local d = deletions
	if not d then
		return
	end
	local ok, pages = pcall(function()
		return d:GetSortedAsync(true, 20, nil, math.floor(Galaxy.now()))
	end)
	if not ok then
		return
	end
	for _, entry in (pages :: DataStorePages):GetCurrentPage() do
		local userId = tonumber(entry.key)
		if userId and not PlayerData.elsewhere(userId) then
			local saved = PlayerData.peek(userId)
			if not saved then
				pcall(function()
					d:RemoveAsync(entry.key)
				end)
			elseif (saved.galaxy or Galaxy.id) == Galaxy.id and saved.deleteAt > 0 then
				Support.erase(userId)
			end
		end
	end
end

-- Admin tools.

local function onTickets(player: Player)
	if not isAdmin(player) then
		Net.fail("Admins only")
	end
	local idx = index
	if not idx then
		return {}
	end
	local ok, pages = pcall(function()
		return idx:GetSortedAsync(false, 25)
	end)
	if not ok then
		Net.fail("Couldn't read tickets")
	end
	local out = {}
	for _, entry in (pages :: DataStorePages):GetCurrentPage() do
		local okT, t = Store.get(Support.STORE, `t_{entry.key}`)
		if okT and type(t) == "table" then
			table.insert(out, t)
		end
	end
	return out
end

local function onReply(player: Player, id: string, text: string)
	if not isAdmin(player) then
		Net.fail("Admins only")
	end
	local ticket: any = nil
	Store.update(Support.STORE, `t_{id}`, function(old)
		if type(old) ~= "table" then
			return nil
		end
		old.status = "answered"
		old.reply = clip(text)
		ticket = old
		return old
	end)
	if not ticket then
		Net.fail("No such ticket")
	end
	Combat.deliver(ticket.userId, {
		kind = "message",
		at = Galaxy.now(),
		from = "Seed War support",
		subject = `Re: your {ticket.kind} report`,
		text = clip(text),
	})
	local idx = index
	if idx then
		pcall(function()
			idx:RemoveAsync(id)
		end)
	end
	return true
end

function Support.init()
	local ok, ds = pcall(DataStoreService.GetOrderedDataStore, DataStoreService, "SeedWarTicketIndex")
	if ok then
		index = ds
	end
	local okD, dd = pcall(DataStoreService.GetOrderedDataStore, DataStoreService, "SeedWarDeletions")
	if okD then
		deletions = dd
	end
	Net.on("ticket", onTicket)
	Net.on("requestDelete", onRequestDelete)
	Net.on("cancelDelete", onCancelDelete)
	Net.on("tickets", onTickets)
	Net.on("replyTicket", onReply)
	PlayerData.loaded:connect(function(userId: number)
		local p = PlayerData.get(userId)
		if p and p.deleteAt > 0 and Galaxy.now() >= p.deleteAt then
			task.spawn(Support.erase, userId)
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		player:SetAttribute("SeedWarAdmin", isAdmin(player))
	end)
end

function Support.start()
	Galaxy.waitLoaded()
	while true do
		task.wait(600)
		pcall(sweep)
	end
end

return Support
