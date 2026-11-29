--!strict
-- The on-screen controls over the map: where you are, what's selected, and the buttons for
-- it (move, fold, stop), plus Home, Next fleet, Go to coordinates and short toasts.
-- Built for thumbs: big buttons along the bottom, inside the phone's safe area.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Grid = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Grid"))
local Path = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Path"))
local Timers = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Timers"))
local Layers = (require :: any)(Config:WaitForChild("Layers"))
local Resources = (require :: any)(Config:WaitForChild("Resources"))
local World = (require :: any)(Config:WaitForChild("World"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local CameraRig = require(script.Parent.CameraRig)

local Hud = {}

-- Extra buttons other controllers add to the selection panel: (selection) -> { {text, fn} }.
Hud.extraActions = {} :: { (any) -> { { any } } }
-- The row of quick buttons at the top right, so other controllers can add theirs.
Hud.topBar = nil :: ScrollingFrame?

local gui: ScreenGui
local coords: TextLabel
local info: Frame
local title: TextLabel
local body: TextLabel
local actions: Frame
local banner: Frame
local bannerText: TextLabel
local toastLabel: TextLabel
local gotoBox: Frame

local toastToken = 0

local function toast(text: string)
	toastToken += 1
	local mine = toastToken
	toastLabel.Text = text
	toastLabel.Visible = true
	task.delay(3, function()
		if toastToken == mine then
			toastLabel.Visible = false
		end
	end)
end

local function layerName(x: number, y: number): string
	local layer = Grid.layerAt(x, y)
	if layer == 0 then
		return "Black hole"
	end
	return Layers.LIST[layer].name
end

local function chargesText(f: any): string
	local full, nextAt = Timers.chargesNow(f.charges, State.now(), World.FOLD_CHARGES, World.FOLD_RECHARGE)
	local s = `Fold charges {full}/{World.FOLD_CHARGES}`
	if nextAt then
		s ..= ` (next in {Ui.duration(nextAt - State.now())})`
	end
	return s
end

local function describe(sel: any): (string, string)
	if sel.kind == "fleet" then
		local f = State.fleets[sel.id]
		if not f then
			return "Fleet", "Out of sight"
		end
		local mine = State.profile and State.profile.guild
		local who = if f.kind == "bot"
			then "Test bot"
			elseif f.kind ~= "player" then "Raiders"
			elseif f.owner == State.userId then "Yours"
			elseif mine and f.guild == mine then `Guild mate [{f.tag or ""}]`
			elseif f.tag then `Guild [{f.tag}]`
			else "Another player"
		local lines = { `{who} · tile {f.x}, {f.y}` }
		if f.owner == State.userId then
			table.insert(lines, chargesText(f))
		end
		if f.move then
			local left = Path.arrivesAt(f.move) - State.now()
			table.insert(lines, `Moving, arrives in {Ui.duration(left)}`)
		end
		return f.name, table.concat(lines, "\n")
	elseif sel.kind == "planet" then
		local p = State.map.planets[sel.id]
		local view = State.planets[sel.id]
		local owner = if view and view.owner == State.userId
			then "Yours"
			elseif view and view.owner then `Held by {view.ownerName or "a player"}`
			elseif view and view.raiders then "Held by raiders"
			else "Free"
		local out = {}
		for r = 1, 4 do
			table.insert(out, `{string.sub(Resources.NAMES[r], 1, 4)} {Ui.short(p.output[r])}`)
		end
		local hp = if view then view.hp else p.maxHp
		local layer = if p.layer == Layers.COLOSSI then "Colossus" else Layers.LIST[p.layer].name
		local lines = {
			`{owner} · {layer} · size {p.size}`,
			`{Resources.NAMES[p.specialty]} planet · HP {Ui.short(hp)}/{Ui.short(p.maxHp)}`,
			`Per min: {table.concat(out, "  ")}`,
		}
		if p.needsGuild then
			table.insert(lines, "Guild planet: needs a guild to encircle")
		end
		return `Planet {p.id}`, table.concat(lines, "\n")
	elseif sel.kind == "moon" then
		local m = State.map.moons[sel.id]
		local hp = State.moons[sel.id] or m.maxHp
		return "Moon", `HP {Ui.short(hp)}/{Ui.short(m.maxHp)} · loot it for resources`
	end
	return `Tile {sel.x}, {sel.y}`, layerName(sel.x, sel.y)
end

local function addAction(text: string, fn: () -> (), color: Color3?)
	Ui.button(text, fn, {
		Size = UDim2.new(0.31, 0, 1, 0),
		BackgroundColor3 = color or Ui.COLORS.panelLight,
		Parent = actions,
	})
end

local function refreshInfo()
	for _, c in actions:GetChildren() do
		if c:IsA("GuiButton") then
			c:Destroy()
		end
	end
	local sel = State.selected
	info.Visible = sel ~= nil
	if not sel then
		return
	end
	local t, b = describe(sel)
	title.Text = t
	body.Text = b
	if sel.kind == "fleet" then
		local f = State.fleets[sel.id]
		if f and f.owner == State.userId and f.kind == "player" then
			addAction("Move", function()
				State.setMode("move")
			end, Ui.COLORS.accent:Lerp(Ui.COLORS.panelLight, 0.5))
			addAction("Fold", function()
				State.setMode("fold")
			end)
			if f.move then
				addAction("Stop", function()
					task.spawn(function()
						local ok, err = Net.request("stop", f.id)
						if not ok then
							toast(err)
						end
					end)
				end)
			end
		end
	end
	for _, extra in Hud.extraActions do
		for _, a in extra(sel) do
			addAction(a[1], a[2], a[3])
		end
	end
end

local function refreshBanner()
	local mode = State.mode
	banner.Visible = mode ~= "idle"
	if mode == "move" then
		bannerText.Text = "Tap where the fleet should go"
	elseif mode == "fold" then
		bannerText.Text = "Tap any free tile to fold there (uses a charge)"
	end
end

local function nextFleet()
	local mine = State.myFleets()
	if #mine == 0 then
		toast("You have no fleets on the map")
		return
	end
	local sel = State.selected
	local i = 1
	if sel and sel.kind == "fleet" then
		for j, f in mine do
			if f.id == sel.id then
				i = j % #mine + 1
			end
		end
	end
	local f = mine[i]
	CameraRig.lookAtTile(f.x, f.y, math.min(CameraRig.distance, 160))
	State.select({ kind = "fleet", id = f.id, x = f.x, y = f.y })
end

local function build()
	gui = Ui.make("ScreenGui", {
		Name = "SeedWarHud",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		DisplayOrder = 5,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})

	-- Top bar: coordinates on the left, quick buttons on the right.
	local top = Ui.make("Frame", {
		Size = UDim2.new(1, -16, 0, 44),
		Position = UDim2.fromOffset(8, 8),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	coords = Ui.label(
		"",
		{ Size = UDim2.new(0.4, 0, 1, 0), MaxText = 18, TextStrokeTransparency = 0.5, Parent = top }
	)
	-- Scrolls sideways when the buttons don't fit (small phones).
	local quick = Ui.make("ScrollingFrame", {
		Size = UDim2.new(0.6, 0, 1, 0),
		Position = UDim2.fromScale(0.4, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollingDirection = Enum.ScrollingDirection.X,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		ScrollBarThickness = 0,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		Parent = top,
	}, {
		Ui.make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	Hud.topBar = quick
	Ui.button("Fleets", nextFleet, { Size = UDim2.new(0, 84, 1, 0), LayoutOrder = 10, Parent = quick })
	Ui.button("Go to", function()
		gotoBox.Visible = not gotoBox.Visible
	end, { Size = UDim2.new(0, 72, 1, 0), LayoutOrder = 11, Parent = quick })
	Ui.button("Map", function()
		CameraRig.distance = if CameraRig.isFar() then 160 else CameraRig.FAR_DISTANCE + 10
	end, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 12, Parent = quick })

	-- Go to X, Y.
	gotoBox = Ui.make("Frame", {
		Size = UDim2.fromOffset(260, 54),
		Position = UDim2.new(1, -268, 0, 58),
		BackgroundColor3 = Ui.COLORS.panel,
		Visible = false,
		Parent = gui,
	}, { Ui.corner(10), Ui.pad(6), Ui.list(Enum.FillDirection.Horizontal) })
	local function box(placeholder: string): TextBox
		return Ui.make("TextBox", {
			PlaceholderText = placeholder,
			Text = "",
			Size = UDim2.new(0, 80, 1, 0),
			BackgroundColor3 = Ui.COLORS.panelLight,
			TextColor3 = Ui.COLORS.text,
			Font = Enum.Font.GothamMedium,
			TextScaled = true,
			ClearTextOnFocus = true,
			Parent = gotoBox,
		}, { Ui.corner(6), Ui.textLimit(18) })
	end
	local xBox, yBox = box("X"), box("Y")
	Ui.button("Go", function()
		local x, y = tonumber(xBox.Text), tonumber(yBox.Text)
		if x and y and Grid.inside(math.floor(x), math.floor(y)) then
			CameraRig.lookAtTile(math.floor(x), math.floor(y), 120)
			gotoBox.Visible = false
		else
			toast(`Enter X and Y from 1 to {Grid.SIZE}`)
		end
	end, { Size = UDim2.new(0, 70, 1, 0), Parent = gotoBox })

	-- Bottom panel: what's selected and its buttons.
	info = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8),
		Size = UDim2.new(1, -16, 0, 170),
		BackgroundColor3 = Ui.COLORS.panel,
		BackgroundTransparency = 0.08,
		Visible = false,
		Parent = gui,
	}, { Ui.corner(12), Ui.pad(10), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(620, 220) }) })
	title = Ui.label(
		"",
		{ Size = UDim2.new(1, -44, 0, 26), Font = Enum.Font.GothamBold, MaxText = 22, Parent = info }
	)
	Ui.button("X", function()
		State.select(nil)
	end, { Size = UDim2.fromOffset(36, 30), Position = UDim2.new(1, -36, 0, 0), Parent = info })
	body = Ui.label("", {
		Size = UDim2.new(1, 0, 0, 70),
		Position = UDim2.fromOffset(0, 28),
		TextColor3 = Ui.COLORS.dim,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		MaxText = 15,
		Parent = info,
	})
	actions = Ui.make("Frame", {
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.new(0, 0, 1, -50),
		BackgroundTransparency = 1,
		Parent = info,
	}, { Ui.list(Enum.FillDirection.Horizontal, 8) })

	-- Mode banner: what the next tap does, with Cancel.
	banner = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 60),
		Size = UDim2.new(0.9, 0, 0, 48),
		BackgroundColor3 = Ui.COLORS.accent:Lerp(Ui.COLORS.panel, 0.55),
		Visible = false,
		Parent = gui,
	}, { Ui.corner(10), Ui.pad(6), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(560, 48) }) })
	bannerText = Ui.label("", { Size = UDim2.new(0.72, 0, 1, 0), MaxText = 16, Parent = banner })
	Ui.button("Cancel", function()
		State.setMode("idle")
	end, { Size = UDim2.new(0.26, 0, 1, 0), Position = UDim2.fromScale(0.74, 0), Parent = banner })

	toastLabel = Ui.label("", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 114),
		Size = UDim2.new(0.9, 0, 0, 40),
		BackgroundTransparency = 0.15,
		BackgroundColor3 = Color3.new(0, 0, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		MaxText = 16,
		ZIndex = 10,
		Parent = gui,
	})
	Ui.make("UICorner", { CornerRadius = UDim.new(0, 8), Parent = toastLabel })
end

function Hud.refresh()
	refreshInfo()
end

function Hud.toast(text: string)
	toast(text)
end

function Hud.init()
	build()
	State.toast:connect(toast)
	State.changed:connect(function(what, id)
		if what == "selection" then
			refreshInfo()
		elseif what == "mode" then
			refreshBanner()
		elseif what == "fleet" or what == "planet" or what == "profile" then
			local sel = State.selected
			if sel and (sel.id == id or what == "profile") then
				refreshInfo()
			end
		end
	end)
end

function Hud.start()
	-- Keep the coordinates and timers on screen fresh.
	while true do
		local x, y = CameraRig.focusTile()
		x, y = math.clamp(x, 1, Grid.SIZE), math.clamp(y, 1, Grid.SIZE)
		coords.Text = `{x}, {y} · {layerName(x, y)}`
		local sel = State.selected
		if sel and sel.kind == "fleet" and State.ready then
			local t, b = describe(sel)
			title.Text = t
			body.Text = b
		end
		task.wait(0.5)
	end
end

return Hud
