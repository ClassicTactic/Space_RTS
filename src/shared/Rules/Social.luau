--!strict
-- Guild and social rules that don't need Roblox services, so they can be tested under Lune.

local Config = require("../Config/Social")

local Social = {}

export type Member = { name: string, rank: string, power: number, joined: number }
export type Guild = {
	id: string,
	galaxy: number,
	name: string,
	tag: string,
	leader: number,
	open: boolean,
	created: number,
	members: { [string]: Member },
	invites: { [string]: number },
	homes: { [string]: boolean },
	targets: { [string]: boolean },
}

local RANK_ORDER = { member = 1, officer = 2, leader = 3 }

function Social.rankValue(rank: string?): number
	return RANK_ORDER[rank or ""] or 0
end

-- Whether a rank may use a guild tool (see Config.CAN).
function Social.can(rank: string?, tool: string): boolean
	local need = Config.CAN[tool]
	return need ~= nil and Social.rankValue(rank) >= Social.rankValue(need)
end

-- Why a guild name can't be used, or nil.
function Social.nameProblem(name: string): string?
	local len = utf8.len(name)
	if not len or len < 3 then
		return "Guild names need at least 3 characters"
	end
	if len > Config.NAME_MAX then
		return `Guild names are at most {Config.NAME_MAX} characters`
	end
	if string.find(name, "^%s") or string.find(name, "%s$") then
		return "No spaces at the start or end"
	end
	return nil
end

-- Tags are exactly 3 letters or digits, stored in capitals.
function Social.cleanTag(tag: string): string?
	local t = string.upper(tag)
	if #t ~= Config.TAG_LEN or string.find(t, "[^A-Z0-9]") then
		return nil
	end
	return t
end

function Social.memberCount(g: Guild): number
	local n = 0
	for _ in g.members do
		n += 1
	end
	return n
end

function Social.officerCount(g: Guild): number
	local n = 0
	for _, m in g.members do
		if m.rank == "officer" then
			n += 1
		end
	end
	return n
end

-- Guild power for display: the members' combined damage per second divided by the
-- number of members, so new weaker members pull the average down.
function Social.guildPower(g: Guild): number
	local total, n = 0, 0
	for _, m in g.members do
		total += m.power or 0
		n += 1
	end
	return if n == 0 then 0 else total / n
end

-- Members for the list: online first, then by rank, then by power.
function Social.sortedMembers(g: Guild, isOnline: (userId: number) -> boolean): { { [string]: any } }
	local out = {}
	for k, m in g.members do
		local id = tonumber(k) :: number
		table.insert(out, {
			userId = id,
			name = m.name,
			rank = m.rank,
			power = m.power or 0,
			online = isOnline(id),
		})
	end
	table.sort(out, function(a, b)
		if a.online ~= b.online then
			return a.online
		end
		local ra, rb = Social.rankValue(a.rank), Social.rankValue(b.rank)
		if ra ~= rb then
			return ra > rb
		end
		if a.power ~= b.power then
			return a.power > b.power
		end
		return a.userId < b.userId
	end)
	return out
end

-- Why `actor` can't change `target`'s rank to `newRank`, or nil. Handing over leadership
-- is newRank = "leader" (the old leader becomes an officer).
function Social.rankProblem(g: Guild, actor: number, target: number, newRank: string): string?
	local a = g.members[tostring(actor)]
	local t = g.members[tostring(target)]
	if not a or not t then
		return "Not in this guild"
	end
	if not Social.can(a.rank, "rank") then
		return "Only the leader can change ranks"
	end
	if actor == target then
		return "Pick another member"
	end
	if RANK_ORDER[newRank] == nil then
		return "Unknown rank"
	end
	if newRank == "officer" and t.rank ~= "officer" and Social.officerCount(g) >= Config.OFFICERS_MAX then
		return `A guild has at most {Config.OFFICERS_MAX} officers`
	end
	return nil
end

-- Applies a rank change that rankProblem allowed.
function Social.setRank(g: Guild, actor: number, target: number, newRank: string)
	local t = g.members[tostring(target)]
	if newRank == "leader" then
		g.members[tostring(actor)].rank = "officer"
		g.leader = target
		if Social.officerCount(g) > Config.OFFICERS_MAX then
			g.members[tostring(actor)].rank = "member"
		end
	end
	t.rank = newRank
end

-- Why `actor` can't remove `target`, or nil.
function Social.kickProblem(g: Guild, actor: number, target: number): string?
	local a = g.members[tostring(actor)]
	local t = g.members[tostring(target)]
	if not a or not t then
		return "Not in this guild"
	end
	if actor == target then
		return "Use Leave instead"
	end
	if not Social.can(a.rank, "kick") then
		return "Only officers can remove members"
	end
	if Social.rankValue(t.rank) >= Social.rankValue(a.rank) then
		return "You can only remove members below your rank"
	end
	return nil
end

-- Removes a member. When the leader leaves, the highest-ranked, most powerful member takes
-- over. Returns false when the guild is now empty.
function Social.removeMember(g: Guild, userId: number): boolean
	local key = tostring(userId)
	local m = g.members[key]
	if not m then
		return Social.memberCount(g) > 0
	end
	g.members[key] = nil
	if g.leader == userId then
		local best: number? = nil
		local bestRank, bestPower = -1, -1
		for k, other in g.members do
			local r = Social.rankValue(other.rank)
			if r > bestRank or (r == bestRank and (other.power or 0) > bestPower) then
				best = tonumber(k)
				bestRank = r
				bestPower = other.power or 0
			end
		end
		if best then
			g.leader = best
			g.members[tostring(best)].rank = "leader"
		end
	end
	return Social.memberCount(g) > 0
end

-- Seconds until a player may receive another transfer (0 = now).
function Social.transportWait(lastReceived: number?, now: number): number
	return math.max(0, (lastReceived or 0) + Config.TRANSPORT_EVERY - now)
end

-- Cleans a transfer request: whole, non-negative amounts no larger than what the sender has.
function Social.transferAmounts(want: { any }, have: { number }): { number }?
	local out = {}
	local any = false
	for i = 1, 4 do
		local v = want[i]
		if type(v) ~= "number" or v ~= v or v < 0 or v == math.huge then
			return nil
		end
		v = math.min(math.floor(v), math.floor(have[i]))
		out[i] = v
		any = any or v > 0
	end
	return if any then out else nil
end

-- Coordinates mentioned in chat ("120, 45" or "120,45"), so the phone can make them links.
function Social.coordinates(text: string): { { number } }
	local out = {}
	for x, y in string.gmatch(text, "(%d+)%s*,%s*(%d+)") do
		table.insert(out, { tonumber(x) :: number, tonumber(y) :: number })
		if #out >= 5 then
			break
		end
	end
	return out
end

-- Names mentioned with @ ("@Nova"), for mention alerts.
function Social.mentions(text: string): { string }
	local out = {}
	for name in string.gmatch(text, "@([%w_]+)") do
		table.insert(out, name)
	end
	return out
end

return Social
