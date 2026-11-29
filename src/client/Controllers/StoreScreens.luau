--!strict
-- The Store sheet (daily loyalty reward, notification opt-in, Robux products) and the
-- Support sheet (tickets under the four GDD headers, account deletion, and the admin list
-- of open tickets).

local ExperienceNotificationService = game:GetService("ExperienceNotificationService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LoyaltyRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Loyalty"))
local Resources = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Resources"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local Hud = require(script.Parent.Hud)
local Panels = require(script.Parent.Panels)
local SocialScreens = require(script.Parent.SocialScreens)

local StoreScreens = {}

local body: ScrollingFrame? = nil
local products: { any } = {}
local tickets: { any } = {}

local function line(s: string, color: Color3?, height: number?)
	Ui.label(s, {
		Size = UDim2.new(1, 0, 0, height or 24),
		TextColor3 = color or Ui.COLORS.text,
		TextWrapped = true,
		MaxText = 15,
		Parent = body,
	})
end

local function row(): Frame
	return Ui.make("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Parent = body,
	}, { Ui.list(Enum.FillDirection.Horizontal, 6) })
end

local function btn(parent: Instance, text: string, fn: () -> (), width: number?, color: Color3?)
	Ui.button(text, fn, {
		Size = UDim2.new(0, width or 110, 1, 0),
		BackgroundColor3 = color or Ui.COLORS.panelLight,
		Parent = parent,
	})
end

local function request(action: string, ...: any): (boolean, any)
	local ok, result = Net.request(action, ...)
	if not ok then
		State.say(result)
	end
	return ok, result
end

local function itemText(r: { any }): string
	local what = if r[1] == "shield" then "shield" else "speed-up"
	local n = r[3] or 1
	return `{if n > 1 then `{n}x ` else ""}{Ui.duration(r[2] * 60)} {what}`
end

-- Store.

local function showStore()
	task.spawn(function()
		local ok, list = request("store")
		products = if ok then list else {}
		Panels.open("store", "Store")
	end)
end

local function storeSheet(b: ScrollingFrame)
	body = b
	local p = State.profile
	if p then
		local ready, streak = LoyaltyRules.next(p.loyalty, State.now())
		line("Daily reward", Ui.COLORS.gold)
		if ready then
			local parts = {}
			for _, r in LoyaltyRules.rewards(streak) do
				table.insert(parts, itemText(r))
			end
			line(`Day {streak}: {table.concat(parts, ", ")}`, nil, 40)
			local r = row()
			btn(r, "Claim", function()
				task.spawn(function()
					if request("claimLoyalty") then
						State.say("Reward added to Items")
					end
				end)
			end, 120, Ui.COLORS.good:Lerp(Ui.COLORS.panelLight, 0.5))
		else
			line(
				`Claimed (day {p.loyalty and p.loyalty.streak or 0}). Next one in {Ui.duration(
					LoyaltyRules.untilNext(State.now())
				)}. Come back daily to climb the ladder.`,
				Ui.COLORS.dim,
				40
			)
		end
	end
	local nr = row()
	btn(nr, "Turn on notifications", function()
		task.spawn(function()
			local ok, can =
				pcall(ExperienceNotificationService.CanPromptOptInAsync, ExperienceNotificationService)
			if ok and can then
				pcall(ExperienceNotificationService.PromptOptIn, ExperienceNotificationService)
			else
				State.say("Notifications are already on, or not available here")
			end
		end)
	end, 220)
	line("Shields, speed-ups and resources", Ui.COLORS.gold)
	if #products == 0 then
		line("Nothing on sale yet.", Ui.COLORS.dim)
	end
	for _, product in products do
		local r = row()
		local label = product.name
		if product.amounts then
			local parts = {}
			for i = 1, 4 do
				if product.amounts[i] > 0 then
					table.insert(
						parts,
						`{Ui.short(product.amounts[i])} {string.sub(Resources.NAMES[i], 1, 4)}`
					)
				end
			end
			label ..= ` ({table.concat(parts, ", ")})`
		end
		Ui.label(label, { Size = UDim2.new(0, 230, 1, 0), MaxText = 14, Parent = r })
		btn(r, `R$ {product.robux}`, function()
			MarketplaceService:PromptProductPurchase(Players.LocalPlayer, product.productId)
		end, 100, Ui.COLORS.good:Lerp(Ui.COLORS.panelLight, 0.5))
	end
	line("Shields drop the moment you make a hostile move. Planets can't be shielded.", Ui.COLORS.dim, 40)
end

-- Support.

local TYPES = {
	{ "player", "Player report", { "Reported player name", "Reason", "Evidence (e.g. a transmission)" } },
	{ "system", "System report", { "What happened", "Where", "Screenshot link (optional)" } },
	{ "feature", "Feature request", { "Idea", "Why it matters" } },
}

local function device(): string
	local kind = if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		then "phone or tablet"
		elseif UserInputService.GamepadEnabled and not UserInputService.KeyboardEnabled then "console"
		else "computer"
	local cam = workspace.CurrentCamera
	local size = if cam then cam.ViewportSize else Vector2.zero
	return `{kind} {math.floor(size.X)}x{math.floor(size.Y)}`
end

local function showSupport()
	task.spawn(function()
		if Players.LocalPlayer:GetAttribute("SeedWarAdmin") then
			local ok, list = Net.request("tickets")
			tickets = if ok then list else {}
		end
		Panels.open("support", "Support")
	end)
end

local function supportSheet(b: ScrollingFrame)
	body = b
	line("Send the team a ticket. Replies arrive in your inbox.", Ui.COLORS.dim)
	for _, t in TYPES do
		local r = row()
		btn(r, t[2], function()
			local fields = {}
			for _, label in t[3] do
				table.insert(fields, { label = label, multiline = label ~= "Reported player name" })
			end
			SocialScreens.openForm(t[2], fields, "Send ticket", function(values)
				if request("ticket", t[1], values, device()) then
					State.say("Ticket sent. Thanks!")
					Panels.close()
				end
			end)
		end, 200)
	end
	local p = State.profile
	line("Account", Ui.COLORS.gold)
	if p and p.deleteAt and p.deleteAt > 0 then
		line(`Your account will be deleted in {Ui.duration(p.deleteAt - State.now())}.`, Ui.COLORS.bad)
		local r = row()
		btn(r, "Cancel deletion", function()
			task.spawn(function()
				if request("cancelDelete") then
					State.say("Deletion cancelled")
				end
			end)
		end, 180)
	else
		local r = row()
		btn(r, "Delete my account", function()
			Panels.confirm(
				"Delete your account? Your ships, planets and items are gone for good after 24 hours. You can cancel until then.",
				function()
					task.spawn(function()
						if request("requestDelete") then
							State.say("Deletion scheduled in 24 hours")
						end
					end)
				end
			)
		end, 200, Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.5))
	end
	if Players.LocalPlayer:GetAttribute("SeedWarAdmin") then
		line(`Open tickets ({#tickets})`, Ui.COLORS.gold)
		for _, t in tickets do
			local parts = {}
			for k, v in t.fields do
				if v ~= "" then
					table.insert(parts, `{k}: {v}`)
				end
			end
			line(
				`{t.kind} from {t.name} ({t.userId}) · galaxy {t.galaxy} · {t.device}`,
				Ui.COLORS.accent,
				30
			)
			line(table.concat(parts, "\n"), Ui.COLORS.dim, 70)
			local r = row()
			btn(r, "Reply", function()
				SocialScreens.openForm(
					`Reply to {t.name}`,
					{
						{ label = "Reply (sent as a transmission)", multiline = true },
					},
					"Send",
					function(values)
						if request("replyTicket", t.id, values[1]) then
							State.say("Reply sent")
							showSupport()
						end
					end
				)
			end)
		end
	end
end

function StoreScreens.init()
	Panels.sheets.store = storeSheet
	Panels.sheets.support = supportSheet
end

function StoreScreens.start()
	local top = Hud.topBar
	while not top do
		task.wait(0.2)
		top = Hud.topBar
	end
	Ui.button("Store", showStore, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 6, Parent = top })
	Ui.button("Help", showSupport, { Size = UDim2.new(0, 56, 1, 0), LayoutOrder = 7, Parent = top })
end

return StoreScreens
