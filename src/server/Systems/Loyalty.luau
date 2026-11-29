--!strict
-- Daily loyalty rewards: free speed-ups and shields for coming back (see Config/Loyalty).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))
local LoyaltyRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Loyalty"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)

local Loyalty = {}

local function onClaim(player: Player)
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading")
	end
	local now = Galaxy.now()
	local ready, streak = LoyaltyRules.next(p.loyalty, now)
	if not ready then
		Net.fail(`Come back in {math.ceil(LoyaltyRules.untilNext(now) / 3600)} hours for the next reward`)
	end
	local rewards = LoyaltyRules.rewards(streak)
	for _, r in rewards do
		ProfileRules.addItem(p, r[1], r[2], r[3])
	end
	p.loyalty = { lastDay = LoyaltyRules.dayOf(now), streak = streak }
	PlayerData.changed(player.UserId)
	return { streak = streak, rewards = rewards }
end

function Loyalty.init()
	Net.on("claimLoyalty", onClaim)
	PlayerData.loaded:connect(function(userId: number)
		local p = PlayerData.get(userId)
		if p and PlayerData.isOnline(userId) and LoyaltyRules.next(p.loyalty, Galaxy.now()) then
			task.delay(8, PlayerData.toast, userId, "Your daily reward is ready: open Store")
		end
	end)
end

return Loyalty
