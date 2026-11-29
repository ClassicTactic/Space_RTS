--!strict
-- Smaller screens around the map: the resource bar, items (speed-ups and shields), the
-- inbox of battle reports and messages, and a pop-up when a battle report arrives.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Resources = (require :: any)(Config:WaitForChild("Resources"))
local Ships = (require :: any)(Config:WaitForChild("Ships"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local Hud = require(script.Parent.Hud)
local FleetScreen = require(script.Parent.FleetScreen)
local CameraRig = require(script.Parent.CameraRig)

local Panels = {}

local gui: ScreenGui
local resLabels: { TextLabel } = {}
local shieldLabel: TextLabel
local sheet: Frame
local sheetTitle: TextLabel
local sheetBody: ScrollingFrame
local popup: Frame
local popupText: TextLabel
local confirmBox: Frame
local confirmText: TextLabel
local confirmYes: (() -> ())? = nil

-- Hooks: other controllers add their own sheets (guild, settings, store...).
Panels.sheets = {} :: { [string]: (body: ScrollingFrame) -> () }
local openSheet: string? = nil

-- Resources shown now: the last settled amount plus income since (milestone 4 adds income).
function Panels.resourcesNow(): { number }
	local p = State.profile
	if not p then
		return { 0, 0, 0, 0 }
	end
	local out = table.clone(p.resources)
	local rate = p.netPerMin
	if rate then
		local dt = math.max(0, State.now() - (p.resAt or State.now()))
		for i = 1, 4 do
			out[i] = math.max(0, out[i] + rate[i] / 60 * dt)
		end
	end
	return out
end

local function clearBody()
	for _, c in sheetBody:GetChildren() do
		if not c:IsA("UIListLayout") then
			c:Destroy()
		end
	end
end

local function line(s: string, color: Color3?, height: number?)
	Ui.label(s, {
		Size = UDim2.new(1, 0, 0, height or 24),
		TextColor3 = color or Ui.COLORS.text,
		TextWrapped = true,
		MaxText = 15,
		Parent = sheetBody,
	})
end

local function buttonRow(): Frame
	return Ui.make("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Parent = sheetBody,
	}, { Ui.list(Enum.FillDirection.Horizontal, 6) })
end

local function kindsText(t: { [string]: number }): string
	local parts = {}
	for kind, n in t do
		local def = Ships.DEFS[kind]
		table.insert(parts, `{n} {if def then def.name else kind}`)
	end
	return if #parts == 0 then "none" else table.concat(parts, ", ")
end

local function lootText(loot: { number }?): string
	if not loot then
		return "nothing"
	end
	local parts = {}
	for i = 1, 4 do
		if (loot[i] or 0) > 0 then
			table.insert(parts, `{Ui.short(loot[i])} {Resources.NAMES[i]}`)
		end
	end
	return if #parts == 0 then "nothing" else table.concat(parts, ", ")
end

function Panels.describeReport(r: any): (string, string)
	if r.kind == "battle" then
		local won = (r.side == "attacker" and r.winner == "attacker")
			or (r.side == "defender" and r.winner == "defender")
		local title = if r.winner == "none"
			then "Battle: no winner"
			elseif won then "Battle won"
			else "Battle lost"
		local mine = if r.side == "attacker" then r.attackerLost else r.defenderLost
		local theirs = if r.side == "attacker" then r.defenderLost else r.attackerLost
		local body =
			`{r.attacker} attacked {r.defender} at {r.x}, {r.y} ({r.rounds} rounds).\nYou lost: {kindsText(
				mine
			)}.\nThey lost: {kindsText(theirs)}.`
		if r.side == "attacker" and won then
			body ..= `\nLoot: {lootText(r.loot)}.`
		end
		for _, d in r.drops or {} do
			body ..= `\nFound a {Ui.duration(d.minutes * 60)} {if d.kind == "shield"
				then "shield"
				else "speed-up"}.`
		end
		return title, body
	elseif r.kind == "moon" then
		local body = `Drained {Ui.short(r.drained)} HP at {r.x}, {r.y}. Loot: {lootText(r.loot)}.`
		if r.destroyed then
			body ..= " The moon broke apart."
		end
		return "Moon raided", body
	elseif r.kind == "message" then
		return r.subject or `From {r.from}`, `From {r.from}\n{r.text}`
	end
	return r.title or "Message", r.text or ""
end

-- Called when a sheet opens (the tutorial listens for the inbox).
Panels.sheetOpened = nil :: ((name: string) -> ())?

local function showSheet(name: string, title: string)
	local hook = Panels.sheetOpened
	if hook and openSheet ~= name then
		hook(name)
	end
	openSheet = name
	sheetTitle.Text = title
	sheet.Visible = true
	clearBody()
	local fill = Panels.sheets[name]
	if fill then
		fill(sheetBody)
	end
	local layout = sheetBody:FindFirstChildOfClass("UIListLayout") :: UIListLayout
	sheetBody.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 16)
end

-- Asks before doing something the player might regret; runs `onYes` if they agree.
function Panels.confirm(text: string, onYes: () -> ())
	confirmText.Text = text
	confirmYes = onYes
	confirmBox.Visible = true
end

-- Before a hostile move under the new player shield: explain that it drops the shield and
-- starts upkeep (GDD: a pop-up reminds the player about upkeep before they drop it).
function Panels.beforeHostile(onYes: () -> ())
	local p = State.profile
	if p and p.shieldUntil > State.now() then
		local extra = if p.shieldKind == "new"
			then " Upkeep starts too, so make sure your planets cover it."
			else ""
		Panels.confirm(`Attacking drops your shield.{extra} Go ahead?`, onYes)
	else
		onYes()
	end
end

function Panels.open(name: string, title: string)
	showSheet(name, title)
end

-- The sheet showing now, or nil.
function Panels.current(): string?
	return if sheet.Visible then openSheet else nil
end

function Panels.close()
	sheet.Visible = false
end

-- The social screens set this: open a transmission to a player (reply from the inbox).
Panels.compose = nil :: ((userId: number, name: string, subject: string?) -> ())?

function Panels.refresh()
	if openSheet and sheet.Visible then
		showSheet(openSheet, sheetTitle.Text)
	end
end

local function itemsSheet()
	local p = State.profile
	if not p then
		return
	end
	local shieldLeft = p.shieldUntil - State.now()
	line(
		if shieldLeft > 0 then `Shield up: {Ui.duration(shieldLeft)} left` else "No shield up",
		Ui.COLORS.gold
	)
	line(
		"Shields drop the moment you attack a player, fleet or planet (moons outside the core are safe).",
		Ui.COLORS.dim,
		40
	)
	local any = false
	for k, n in p.items.shield do
		any = true
		local r = buttonRow()
		local minutes = tonumber(k) or 0
		Ui.label(
			`{Ui.duration(minutes * 60)} shield x{n}`,
			{ Size = UDim2.new(0, 170, 1, 0), MaxText = 15, Parent = r }
		)
		Ui.button("Use", function()
			task.spawn(function()
				local ok, err = Net.request("useShield", minutes)
				if not ok then
					State.say(err)
				end
			end)
		end, { Size = UDim2.new(0, 80, 1, 0), Parent = r })
	end
	for k, n in p.items.speedup do
		any = true
		line(`{Ui.duration((tonumber(k) or 0) * 60)} speed-up x{n} (use it from a ship's menu)`)
	end
	if not any then
		line("No items yet. Wins can drop speed-ups and shields.", Ui.COLORS.dim)
	end
end

local function inboxSheet()
	local p = State.profile
	if not p or #p.inbox == 0 then
		line("Nothing here yet. Battle reports and transmissions arrive here.", Ui.COLORS.dim, 40)
		return
	end
	for _, r in p.inbox do
		local title, body = Panels.describeReport(r)
		line(title, Ui.COLORS.gold)
		line(body, Ui.COLORS.dim, 80)
		if r.x and r.y then
			local br = buttonRow()
			Ui.button(`Go to {r.x}, {r.y}`, function()
				sheet.Visible = false
				CameraRig.lookAtTile(r.x, r.y, 120)
			end, { Size = UDim2.new(0, 160, 1, 0), Parent = br })
		end
		local compose = Panels.compose
		if r.kind == "message" and r.fromId and compose then
			local br = buttonRow()
			Ui.button("Reply", function()
				compose(r.fromId, r.from, if r.subject then `Re: {r.subject}` else nil)
			end, { Size = UDim2.new(0, 120, 1, 0), Parent = br })
		end
	end
end

local function showPopup(r: any)
	local title, body = Panels.describeReport(r)
	popupText.Text = `{title}\n{body}`
	popup.Visible = true
end

local function build()
	gui = Ui.make("ScreenGui", {
		Name = "SeedWarPanels",
		ResetOnSpawn = false,
		DisplayOrder = 10,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	-- Resource bar under the coordinates.
	local bar = Ui.make("Frame", {
		Size = UDim2.new(0, 330, 0, 30),
		Position = UDim2.fromOffset(8, 56),
		BackgroundColor3 = Ui.COLORS.panel,
		BackgroundTransparency = 0.2,
		Parent = gui,
	}, { Ui.corner(8), Ui.pad(4), Ui.list(Enum.FillDirection.Horizontal, 4) })
	for i = 1, 4 do
		resLabels[i] = Ui.label("0", {
			Size = UDim2.new(0.25, -4, 1, 0),
			TextColor3 = Ui.RESOURCE_COLORS[i],
			TextXAlignment = Enum.TextXAlignment.Center,
			MaxText = 14,
			Parent = bar,
		})
	end
	shieldLabel = Ui.label("", {
		Size = UDim2.new(0, 330, 0, 22),
		Position = UDim2.fromOffset(8, 90),
		TextColor3 = Ui.COLORS.accent,
		MaxText = 13,
		TextStrokeTransparency = 0.5,
		Parent = gui,
	})

	-- A sheet that slides over the map for lists.
	sheet = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -24, 1, -24),
		BackgroundColor3 = Ui.COLORS.panel,
		Visible = false,
		ZIndex = 5,
		Parent = gui,
	}, { Ui.corner(12), Ui.pad(10), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(640, 900) }) })
	sheetTitle = Ui.label("", {
		Size = UDim2.new(1, -56, 0, 32),
		Font = Enum.Font.GothamBold,
		MaxText = 22,
		ZIndex = 5,
		Parent = sheet,
	})
	Ui.button("X", function()
		sheet.Visible = false
		openSheet = nil
	end, { Size = UDim2.fromOffset(44, 36), Position = UDim2.new(1, -44, 0, 0), ZIndex = 5, Parent = sheet })
	sheetBody = Ui.make("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, -44),
		Position = UDim2.fromOffset(0, 44),
		BackgroundTransparency = 1,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		ZIndex = 5,
		Parent = sheet,
	}, { Ui.make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })

	-- Battle report pop-up.
	popup = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.new(0.9, 0, 0, 200),
		BackgroundColor3 = Ui.COLORS.panelLight,
		Visible = false,
		ZIndex = 8,
		Parent = gui,
	}, { Ui.corner(12), Ui.pad(12), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(520, 260) }) })
	popupText = Ui.label("", {
		Size = UDim2.new(1, 0, 1, -50),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		MaxText = 16,
		ZIndex = 8,
		Parent = popup,
	})
	local function closePopup()
		popup.Visible = false
	end
	local okProps = {
		Size = UDim2.new(0, 100, 0, 40),
		Position = UDim2.new(0.5, -50, 1, -40),
		ZIndex = 8,
		Parent = popup,
	}
	Ui.button("OK", closePopup, okProps)

	confirmBox = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.new(0.9, 0, 0, 170),
		BackgroundColor3 = Ui.COLORS.panelLight,
		Visible = false,
		ZIndex = 9,
		Parent = gui,
	}, { Ui.corner(12), Ui.pad(12), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(480, 200) }) })
	confirmText = Ui.label("", {
		Size = UDim2.new(1, 0, 1, -50),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		MaxText = 16,
		ZIndex = 9,
		Parent = confirmBox,
	})
	local function yes()
		confirmBox.Visible = false
		local fn = confirmYes
		confirmYes = nil
		if fn then
			fn()
		end
	end
	local function no()
		confirmBox.Visible = false
		confirmYes = nil
	end
	local yesProps = {
		Size = UDim2.new(0.45, 0, 0, 40),
		Position = UDim2.new(0.55, 0, 1, -40),
		ZIndex = 9,
		Parent = confirmBox,
	}
	local noProps = {
		Size = UDim2.new(0.45, 0, 0, 40),
		Position = UDim2.new(0, 0, 1, -40),
		ZIndex = 9,
		Parent = confirmBox,
	}
	Ui.button("Go ahead", yes, yesProps)
	Ui.button("Cancel", no, noProps)
end

local function devSheet()
	line("Test place tools. Only you can see these, and never in the live game.", Ui.COLORS.dim, 40)
	local function tool(label: string, name: string, amount: number?)
		local r = buttonRow()
		Ui.button(label, function()
			task.spawn(function()
				local ok, err = Net.request("dev", name, amount)
				State.say(if ok then "Done" else err)
			end)
		end, { Size = UDim2.new(0, 220, 1, 0), Parent = r })
	end
	tool("+100k of every resource", "resources")
	tool("Finish all timers now", "finish")
	tool("Skip 1 hour", "skip", 3600)
	tool("Skip 1 day", "skip", 86400)
	tool("Load test: 200 bot fleets", "loadtest", 200)
	tool("Stop the load test", "stoptest")
end

function Panels.init()
	build()
	Panels.sheets.items = itemsSheet
	Panels.sheets.inbox = inboxSheet
	Panels.sheets.dev = devSheet
	Net.on(Net.PUSHES.report, showPopup)
	Net.on(Net.PUSHES.moon, function(data)
		State.moons[data.id] = data.hp
		State.changed:fire("moon", data.id)
	end)
	State.changed:connect(function(what)
		if what == "profile" then
			Panels.refresh()
		end
	end)
end

function Panels.start()
	local top = Hud.topBar
	if top then
		Ui.button("Fleet", function()
			local p = State.profile
			if p then
				local ids = {}
				for fid in p.fleets do
					table.insert(ids, fid)
				end
				table.sort(ids)
				FleetScreen.open(ids[1])
			end
		end, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 1, Parent = top })
		Ui.button("Items", function()
			showSheet("items", "Items")
		end, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 2, Parent = top })
		Ui.button("Inbox", function()
			showSheet("inbox", "Inbox")
		end, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 3, Parent = top })
		if Players.LocalPlayer:GetAttribute("SeedWarDev") then
			Ui.button("Test", function()
				showSheet("dev", "Test tools")
			end, { Size = UDim2.new(0, 56, 1, 0), LayoutOrder = 20, Parent = top })
		end
	end
	while true do
		local res = Panels.resourcesNow()
		for i = 1, 4 do
			resLabels[i].Text = Ui.short(res[i])
		end
		local p = State.profile
		if p then
			local left = p.shieldUntil - State.now()
			local paused = p.shieldKind == "new" and left > 0
			shieldLabel.Text = if left > 0
				then `Shield: {Ui.duration(left)}` .. (if paused then " · upkeep paused" else "")
				else ""
		end
		task.wait(0.5)
	end
end

return Panels
