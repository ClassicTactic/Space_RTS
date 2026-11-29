--!strict
-- Push notifications through Roblox experience notifications (Open Cloud). Sent when a
-- craft or upgrade finishes while the player is away, when their fleets are attacked while
-- they're offline, and when they're @mentioned in guild chat. Alerts when an enemy's shield
-- drops are never sent (GDD).
--
-- Setup (see README): create a notification string for each kind in the Creator Dashboard
-- (Engagement > Notifications) and paste its id below; create an Open Cloud API key with
-- the user-notification write permission and add it as the experience secret named in
-- SECRET. Until both are set, nothing is sent. Players opt in from the Store sheet.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))

local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local Combat = require(script.Parent.Combat)

local Notify = {}

Notify.SECRET = "OpenCloudNotifications"
-- Notification string ids from the Creator Dashboard. Empty = that kind is off.
Notify.TEMPLATES = {
	done = "", -- e.g. "Your ships are ready, Commander"
	attacked = "", -- e.g. "Your fleet was attacked"
	mention = "", -- e.g. "{name} mentioned you in guild chat"
}
Notify.ATTACK_GAP = 3600 -- at most one attack alert an hour

local queue: MemoryStoreSortedMap? = nil
local apiKey: any = nil
local job = if game.JobId ~= "" then game.JobId else "studio"

local function enabled(kind: string): boolean
	return apiKey ~= nil and queue ~= nil and (Notify.TEMPLATES :: any)[kind] ~= ""
end

-- Queues a notification to go out at `at` (seconds, server time). A newer one of the same
-- kind replaces the older one.
function Notify.queue(userId: number, kind: string, at: number, params: { [string]: string }?)
	if not enabled(kind) or userId <= 0 then
		return
	end
	local q = queue :: MemoryStoreSortedMap
	task.spawn(pcall, function()
		q:SetAsync(`{userId}:{kind}`, { u = userId, k = kind, p = params }, 45 * 86400, math.floor(at))
	end)
end

function Notify.cancel(userId: number, kind: string)
	local q = queue
	if q then
		task.spawn(pcall, function()
			q:RemoveAsync(`{userId}:{kind}`)
		end)
	end
end

local function send(userId: number, kind: string, params: { [string]: string }?)
	local parameters = {}
	for k, v in params or {} do
		parameters[k] = { string_value = v }
	end
	local body = HttpService:JSONEncode({
		source = { universe = `universes/{game.GameId}` },
		payload = {
			message_id = (Notify.TEMPLATES :: any)[kind],
			type = "MOMENT",
			parameters = parameters,
		},
		analytics_data = { category = kind },
	})
	local ok, res = pcall(HttpService.RequestAsync, HttpService, {
		Url = `https://apis.roblox.com/cloud/v2/users/{userId}/notifications`,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json", ["x-api-key"] = apiKey },
		Body = body,
	})
	if not ok or not res.Success then
		warn(`[Notify] {kind} to {userId} failed: {if ok then res.StatusCode else res}`)
	end
end

-- Sends what's due. Each entry is claimed first so two servers never send the same one.
local function sendDue()
	local q = queue :: MemoryStoreSortedMap
	local ok, items = pcall(function()
		return q:GetRangeAsync(
			Enum.SortDirection.Ascending,
			50,
			nil,
			{ sortKey = math.floor(Galaxy.now()) + 1 }
		)
	end)
	if not ok or type(items) ~= "table" then
		return
	end
	for _, item in items do
		local claimed = false
		pcall(function()
			q:UpdateAsync(item.key, function(old)
				if not old or old.c then
					return nil
				end
				old.c = job
				claimed = true
				return old
			end, 600)
		end)
		if claimed then
			local v = item.value
			if not PlayerData.isOnline(v.u) then
				send(v.u, v.k, v.p)
			end
			pcall(function()
				q:RemoveAsync(item.key)
			end)
		end
	end
end

local lastAttackAlert: { [number]: number } = {}

function Notify.init()
	local ok, q = pcall(MemoryStoreService.GetSortedMap, MemoryStoreService, "SeedWarNotify")
	if ok then
		queue = q
	end
	local okKey, secret = pcall(HttpService.GetSecret, HttpService, Notify.SECRET)
	if okKey then
		apiKey = secret
	end
	-- Away with something cooking: tell them when it's ready.
	PlayerData.released:connect(function(userId: number)
		local p = PlayerData.peek(userId)
		local at = p and ProfileRules.nextDoneAt(p)
		if at and at > Galaxy.now() + 60 then
			Notify.queue(userId, "done", at)
		end
	end)
	PlayerData.loaded:connect(function(userId: number)
		if PlayerData.isOnline(userId) then
			Notify.cancel(userId, "done")
		end
	end)
	Combat.fought:connect(function(_attacker: number, defender: number)
		if defender <= 0 or PlayerData.isOnline(defender) or PlayerData.elsewhere(defender) then
			return
		end
		local now = Galaxy.now()
		if now - (lastAttackAlert[defender] or 0) >= Notify.ATTACK_GAP then
			lastAttackAlert[defender] = now
			Notify.queue(defender, "attacked", now)
		end
	end)
end

function Notify.start()
	if not apiKey then
		print("[Notify] no Open Cloud key set: push notifications are off")
		return
	end
	while true do
		task.wait(30)
		sendDue()
	end
end

return Notify
