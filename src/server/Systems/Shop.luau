--!strict
-- Robux purchases. The phone prompts a Developer Product; Roblox calls ProcessReceipt on a
-- server where the buyer is, and we grant it there. Every grant is recorded on the profile
-- (purchase id) and saved before telling Roblox it's done, so a retried receipt is never
-- granted twice and a failed save is retried by Roblox later.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))
local StoreConfig = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Store"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local Economy = require(script.Parent.Economy)

local Shop = {}

Shop.PURCHASES_KEPT = 100

local prices: { [number]: { at: number, robux: number? } } = {}

local function priceOf(productId: number): number?
	local hit = prices[productId]
	if hit and os.clock() - hit.at < 600 then
		return hit.robux
	end
	local ok, info =
		pcall(MarketplaceService.GetProductInfo, MarketplaceService, productId, Enum.InfoType.Product)
	local robux = if ok and type(info) == "table" then info.PriceInRobux else nil
	prices[productId] = { at = os.clock(), robux = robux }
	return robux
end

-- Gives a product to a profile. Returns a short description for the toast.
function Shop.grant(p: any, product: any, now: number): string
	if product.kind == "resources" then
		Economy.settle(p, now)
		ProfileRules.gain(p, product.amounts)
	else
		ProfileRules.addItem(p, product.kind, product.minutes, product.count or 1)
	end
	ProfileRules.count(p, "purchases")
	return product.name
end

local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local userId = receipt.PlayerId
	local purchaseId = tostring(receipt.PurchaseId)
	local product = StoreConfig.byProductId(receipt.ProductId)
	if not product then
		warn(`[Shop] unknown product {receipt.ProductId}; set its id in Config/Store`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- The buyer's profile must be loaded here; wait a little for a fresh join.
	local p = PlayerData.get(userId)
	local waited = 0
	while not p and waited < 10 and Players:GetPlayerByUserId(userId) do
		task.wait(0.5)
		waited += 0.5
		p = PlayerData.get(userId)
	end
	if not p or not PlayerData.isOnline(userId) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if table.find(p.purchases, purchaseId) then
		-- Already granted; maybe the save went through but the answer didn't.
		return if PlayerData.save(userId, false)
			then Enum.ProductPurchaseDecision.PurchaseGranted
			else Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local name = Shop.grant(p, product, Galaxy.now())
	table.insert(p.purchases, purchaseId)
	while #p.purchases > Shop.PURCHASES_KEPT do
		table.remove(p.purchases, 1)
	end
	PlayerData.changed(userId)
	if not PlayerData.save(userId, false) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	PlayerData.toast(userId, `Thanks! {name} added`)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- The store list for the phone: products on sale, with Roblox's current price.
local function onStore(_player: Player)
	local out = {}
	for _, product in StoreConfig.PRODUCTS do
		if product.productId ~= 0 then
			table.insert(out, {
				key = product.key,
				name = product.name,
				kind = product.kind,
				productId = product.productId,
				robux = priceOf(product.productId) or product.robux,
				amounts = product.amounts,
			})
		end
	end
	return out
end

function Shop.init()
	MarketplaceService.ProcessReceipt = processReceipt
	Net.on("store", onStore)
end

return Shop
