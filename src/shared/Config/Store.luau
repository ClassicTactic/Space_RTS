--!strict
-- What the Robux store sells. Source: GDD "Monetization" (shields, speed-ups and resource
-- packs; prices and pack sizes still to be decided, so the numbers here are placeholders).
--
-- To sell an item: create a Developer Product for it in the Creator Dashboard (Monetization >
-- Developer Products), set its Robux price there, and paste its product id into `productId`.
-- Items with productId 0 are hidden from the store. The price shown in game is read from
-- Roblox, so the dashboard price is the one that counts; `robux` is only a planning note.

export type Product = {
	key: string,
	name: string,
	kind: "shield" | "speedup" | "resources",
	minutes: number?, -- shields and speed-ups
	amounts: { number }?, -- resource packs: { Fluxium, Structium, Silicon, Carbon }
	count: number?, -- items per purchase (default 1)
	robux: number, -- planned price (placeholder)
	productId: number, -- Developer Product id from the Creator Dashboard (0 = not on sale)
}

local Store = {}

local function minutesName(m: number): string
	if m < 1 then
		return `{math.floor(m * 60)} sec`
	elseif m < 60 then
		return `{m} min`
	elseif m < 1440 then
		return `{m // 60} hours`
	end
	return `{m // 1440} days`
end

Store.PRODUCTS = {} :: { Product }

-- Shields: every GDD tier. Placeholder prices scale gently with length.
local SHIELD_PRICES = {
	[180] = 25,
	[480] = 49,
	[720] = 69,
	[1440] = 99,
	[4320] = 249,
	[10080] = 499,
	[21600] = 899,
	[43200] = 1499,
}
for _, m in { 180, 480, 720, 1440, 4320, 10080, 21600, 43200 } do
	table.insert(Store.PRODUCTS, {
		key = `shield_{m}`,
		name = `{minutesName(m)} shield`,
		kind = "shield",
		minutes = m,
		robux = SHIELD_PRICES[m],
		productId = 0,
	})
end

-- Speed-ups: the GDD tiers from 5 minutes up (the shorter ones come from loot and loyalty).
local SPEEDUP_PRICES = {
	[5] = 5,
	[15] = 10,
	[60] = 25,
	[180] = 59,
	[480] = 129,
	[1440] = 299,
	[4320] = 699,
	[10080] = 1399,
	[43200] = 4999,
}
for _, m in { 5, 15, 60, 180, 480, 1440, 4320, 10080, 43200 } do
	table.insert(Store.PRODUCTS, {
		key = `speedup_{m}`,
		name = `{minutesName(m)} speed-up`,
		kind = "speedup",
		minutes = m,
		robux = SPEEDUP_PRICES[m],
		productId = 0,
	})
end

-- Resource packs: all four resources. Sizes are placeholders measured against an outer rim
-- planet's output (about 1,500 a minute in total).
for _, pack in
	{
		{ "small", "Small resource pack", { 5000, 15000, 15000, 15000 }, 49 },
		{ "medium", "Medium resource pack", { 25000, 75000, 75000, 75000 }, 199 },
		{ "large", "Large resource pack", { 125000, 375000, 375000, 375000 }, 799 },
		{ "flux", "Fluxium crate", { 30000, 0, 0, 0 }, 99 },
	}
do
	table.insert(Store.PRODUCTS, {
		key = `res_{pack[1]}`,
		name = pack[2],
		kind = "resources",
		amounts = pack[3],
		robux = pack[4],
		productId = 0,
	})
end

function Store.byKey(key: string): Product?
	for _, p in Store.PRODUCTS do
		if p.key == key then
			return p
		end
	end
	return nil
end

function Store.byProductId(id: number): Product?
	if id == 0 then
		return nil
	end
	for _, p in Store.PRODUCTS do
		if p.productId == id then
			return p
		end
	end
	return nil
end

return Store
