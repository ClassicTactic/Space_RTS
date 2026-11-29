--!strict
-- Income and upkeep. Every planet a player holds pays its output (less bombardment cuts)
-- each minute; every ship costs upkeep. Resources are worked out from timestamps with
-- shared/Rules/Economy, so offline time counts exactly: when a resource runs dry, the
-- cheapest ship paying it is lost every 3 seconds. No upkeep under the new player shield.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local EconomyRules = (require :: any)(Rules:WaitForChild("Economy"))
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))
local Ships = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Ships"))
local Combat = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Combat"))

local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)

local Economy = {}

-- Extra income sources plug in here (guild planets pay members in milestone 6).
Economy.extraIncome = {} :: { (p: any) -> { number } }

function Economy.incomeOf(p: any): { number }
	local total = { 0, 0, 0, 0 }
	for _, id in p.planets do
		local s = Galaxy.planets[id]
		local planet = Galaxy.planet(id)
		if s and planet and s.owner == p.userId and not planet.needsGuild then
			local y = EconomyRules.yields(planet.output, Galaxy.planetHarass(id))
			for i = 1, 4 do
				total[i] += y[i]
			end
		end
	end
	for _, extra in Economy.extraIncome do
		local add = extra(p)
		for i = 1, 4 do
			total[i] += add[i] or 0
		end
	end
	return total
end

local function upkeepPaused(p: any, now: number): boolean
	return p.shieldKind == "new" and p.shieldUntil > now
end

-- Brings a profile's resources up to now and applies any upkeep losses.
function Economy.settle(p: any, now: number)
	local seconds = now - (p.resAt or now)
	local income = Economy.incomeOf(p)
	local ships = {}
	for id, s in p.ships do
		table.insert(ships, { id = id, kind = s.kind, level = s.level })
	end
	table.sort(ships, function(a, b)
		return a.id < b.id
	end)
	if seconds > 0 then
		local paused = upkeepPaused(p, now)
		local result = EconomyRules.settle(p.resources, income, ships, seconds, paused)
		p.resources = result.resources
		if #result.lost > 0 then
			local counts = {}
			for _, lost in result.lost do
				local s = p.ships[lost.id]
				if s then
					local fid = s.fleet
					p.ships[lost.id] = nil
					p.queues[lost.id] = nil
					counts[s.kind] = (counts[s.kind] or 0) + 1
					if fid then
						ProfileRules.dissolveIfHeadless(p, fid)
					end
				end
			end
			local parts = {}
			for kind, n in counts do
				table.insert(parts, `{n} {Ships.DEFS[kind].name}`)
			end
			ProfileRules.addToInbox(p, {
				kind = "notice",
				at = now,
				title = "Upkeep failed",
				text = `A resource ran out and these ships were lost: {table.concat(parts, ", ")}. Capture planets or cut your fleet to balance upkeep.`,
			})
			PlayerData.syncFleets(p)
			PlayerData.toast(p.userId, "Upkeep failed: ships were lost")
			ships = {}
			for id, s in p.ships do
				table.insert(ships, { id = id, kind = s.kind, level = s.level })
			end
		end
	end
	p.resAt = now
	p.incomePerMin = income
	local net = table.clone(income)
	if not upkeepPaused(p, now) then
		local up = EconomyRules.upkeepTotal(ships)
		for i = 1, 4 do
			net[i] -= up[i]
		end
	end
	p.netPerMin = net
end

-- An hour before the new player shield ends, remind the player that upkeep starts.
local function remind(p: any, now: number)
	if p.shieldKind == "new" and not p.flags.shieldWarned then
		local left = p.shieldUntil - now
		if left > 0 and left <= Combat.NEW_PLAYER_WARN then
			p.flags.shieldWarned = true
			ProfileRules.addToInbox(p, {
				kind = "notice",
				at = now,
				title = "New player shield ends soon",
				text = "In about an hour your shield ends and upkeep starts. Make sure your planets cover your fleets' Fluxium and Carbon upkeep.",
			})
			PlayerData.toast(p.userId, "Your new player shield ends in an hour")
		end
	end
end

function Economy.init()
	PlayerData.loaded:connect(function(userId)
		local p = PlayerData.get(userId)
		if p then
			Economy.settle(p, Galaxy.now())
			PlayerData.changed(userId)
		end
	end)
end

function Economy.start()
	while true do
		task.wait(5)
		local now = Galaxy.now()
		for userId, p in PlayerData.all() do
			local before = p.netPerMin and table.clone(p.netPerMin) or { 0, 0, 0, 0 }
			local shipsBefore = 0
			for _ in p.ships do
				shipsBefore += 1
			end
			Economy.settle(p, now)
			remind(p, now)
			-- The phone counts resources up from the rates, so push only when a rate or the
			-- ship list changed. Otherwise just mark the profile for the next save.
			local changed = false
			for i = 1, 4 do
				if math.abs((p.netPerMin[i] or 0) - (before[i] or 0)) > 1e-6 then
					changed = true
				end
			end
			local shipsAfter = 0
			for _ in p.ships do
				shipsAfter += 1
			end
			if changed or shipsAfter ~= shipsBefore then
				PlayerData.changed(userId)
			else
				PlayerData.touch(userId)
			end
		end
	end
end

return Economy
