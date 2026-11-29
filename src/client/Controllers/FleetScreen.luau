--!strict
-- The fleet screen: a fleet's formation on the 12 x 12 fleet map, the selected ship's menu
-- (upgrade, aura hulls, crafting and its queue), fleet options and presets, and the ship
-- inventory of stragglers. Edits to the formation are local until Save.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local Config = Shared:WaitForChild("Config")
local Ships = (require :: any)(Config:WaitForChild("Ships"))
local Auras = (require :: any)(Config:WaitForChild("Auras"))
local Levels = (require :: any)(Rules:WaitForChild("Levels"))
local Formation = (require :: any)(Rules:WaitForChild("Formation"))
local ProfileRules = (require :: any)(Rules:WaitForChild("Profile"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)

local FleetScreen = {}

local SHIP_STYLE: { [string]: { Color3 | string } } = {
	seed = { Color3.fromRGB(240, 200, 80), "S" },
	craft = { Color3.fromRGB(120, 200, 140), "C" },
	warship = { Color3.fromRGB(230, 90, 90), "W" },
	refinery = { Color3.fromRGB(200, 140, 70), "R" },
	railgun = { Color3.fromRGB(110, 170, 255), "r" },
	emp = { Color3.fromRGB(190, 120, 255), "e" },
	shield = { Color3.fromRGB(90, 220, 230), "s" },
	bomb = { Color3.fromRGB(255, 150, 90), "b" },
}

local gui: ScreenGui
local tabs: Frame
local gridFrame: Frame
local cells: { [number]: TextButton } = {}
local side: ScrollingFrame
local status: TextLabel

local fleetId: string? = nil -- nil = the ship inventory
local selectedShip: string? = nil
local draft: { [string]: { number } } = {} -- unsaved positions: shipId -> { x, y, rot }

local GRID = Ships.FLEET_GRID

local function profile(): any
	return State.profile
end

local function call(action: string, ...: any): (boolean, any)
	local ok, result = Net.request(action, ...)
	if not ok then
		State.say(result)
	end
	return ok, result
end

-- The fleet as it looks with unsaved edits.
local function draftFleet(): any
	local p = profile()
	if not p or not fleetId then
		return { id = "", ships = {} }
	end
	local ships = {}
	for _, s in ProfileRules.fleetShips(p, fleetId) do
		local c = table.clone(s)
		local d = draft[s.id]
		if d then
			c.x, c.y, c.rot = d[1], d[2], d[3]
		end
		table.insert(ships, c)
	end
	return { id = fleetId, ships = ships }
end

local function clearChildren(parent: Instance, keep: string?)
	for _, c in parent:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and c.Name ~= keep then
			c:Destroy()
		end
	end
end

local refresh: () -> ()

local function drawGrid()
	for _, cell in cells do
		cell.BackgroundColor3 = Ui.COLORS.panel
		cell.Text = ""
	end
	if not fleetId then
		gridFrame.Visible = false
		return
	end
	gridFrame.Visible = true
	local fleet = draftFleet()
	for _, s in fleet.ships do
		local style = SHIP_STYLE[s.kind]
		for _, t in Formation.shipTiles(s) do
			local cell = cells[t.y * GRID + t.x]
			if cell then
				local color = style[1] :: Color3
				cell.BackgroundColor3 = if s.id == selectedShip
					then color:Lerp(Color3.new(1, 1, 1), 0.45)
					else color
				cell.Text = style[2] :: string
			end
		end
	end
	local problem = Formation.problem(fleet)
	local dirty = next(draft) ~= nil
	status.Text = if problem
		then problem
		elseif dirty then "Unsaved changes. Tap Save formation."
		else "Front faces right. Tap a ship, then move or rotate it."
	status.TextColor3 = if problem then Ui.COLORS.bad else Ui.COLORS.dim
end

local function shipAt(x: number, y: number): string?
	for _, s in draftFleet().ships do
		for _, t in Formation.shipTiles(s) do
			if t.x == x and t.y == y then
				return s.id
			end
		end
	end
	return nil
end

local function nudge(dx: number, dy: number, drot: number)
	local id = selectedShip
	if not id then
		State.say("Tap a ship first")
		return
	end
	for _, s in draftFleet().ships do
		if s.id == id then
			draft[id] = { s.x + dx, s.y + dy, (s.rot + drot) % 4 }
		end
	end
	drawGrid()
end

local function row(parent: Instance, height: number): Frame
	return Ui.make("Frame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundTransparency = 1,
		Parent = parent,
	}, { Ui.list(Enum.FillDirection.Horizontal, 6) })
end

local function text(parent: Instance, s: string, height: number?, color: Color3?)
	Ui.label(s, {
		Size = UDim2.new(1, 0, 0, height or 22),
		TextColor3 = color or Ui.COLORS.text,
		TextWrapped = true,
		MaxText = 15,
		Parent = parent,
	})
end

local function smallButton(parent: Instance, label: string, fn: () -> (), width: number?)
	Ui.button(label, fn, { Size = UDim2.new(0, width or 96, 1, 0), Parent = parent })
end

local function timeLeft(job: any): string
	return Ui.duration(job.startedAt + job.duration - State.now())
end

local function firstSpeedup(): number?
	local p = profile()
	local best: number? = nil
	for k, n in p.items.speedup do
		local m = tonumber(k)
		if m and n > 0 and (best == nil or m > best) then
			best = m
		end
	end
	return best
end

local function shipMenu(s: any)
	local p = profile()
	local def = Ships.DEFS[s.kind]
	text(side, `{def.name} · level {s.level}`, 26, Ui.COLORS.gold)
	local fleet = if s.fleet then ProfileRules.fleetOf(p, s.fleet) else nil
	text(
		side,
		`HP {Ui.short(s.hp)}/{Ui.short(Formation.maxHp(s, fleet))}  ·  damage {Ui.short(
			Levels.stat(s.kind, s.level, "atk")
		)}/s  ·  capture {Ui.short(Levels.stat(s.kind, s.level, "cap"))}`,
		22,
		Ui.COLORS.dim
	)

	-- Upgrade
	local r = row(side, 40)
	if s.upgrade then
		text(side, `Upgrading to level {s.upgrade.level}: {timeLeft(s.upgrade)} left`, 22)
		smallButton(r, "Cancel", function()
			call("cancelUpgrade", s.id)
		end)
		local sp = firstSpeedup()
		if sp then
			smallButton(r, `Speed up {Ui.duration(sp * 60)}`, function()
				call("speedUp", "ship", s.id, nil, sp)
			end, 150)
		end
	else
		local block = Levels.upgradeBlock(s.kind, s.level, ProfileRules.seedLevel(p))
		if block then
			text(side, `Upgrade: {block}`, 22, Ui.COLORS.dim)
		else
			local cost = Levels.upgradeCost(s.kind, s.level)
			text(
				side,
				`Upgrade: {ProfileRules.costText(cost)} · {Ui.duration(
					Levels.upgradeTime(s.kind, s.level) * 60
				)}`,
				34,
				Ui.COLORS.dim
			)
			smallButton(r, "Upgrade", function()
				call("upgrade", s.id)
			end)
		end
		if fleetId and Ships.SECONDARY[s.kind] then
			smallButton(r, `All {def.name}s`, function()
				call("upgradeAll", fleetId, s.kind)
			end, 150)
		end
	end

	-- Aura hulls
	for i, h in s.hulls or {} do
		local label = if h.aura then `{h.aura} aura` else "no aura type"
		text(side, `Aura hull {i}: {label}, level {h.level}`, 22)
		local hr = row(side, 40)
		for _, t in Auras.TYPES do
			smallButton(hr, t, function()
				call("setAura", s.id, i, t)
			end, 80)
		end
		if h.upgrade then
			text(side, `Leveling: {timeLeft(h.upgrade)} left`, 22, Ui.COLORS.dim)
		elseif h.aura then
			smallButton(hr, "Level up", function()
				call("auraUpgrade", s.id, i)
			end, 90)
		end
	end

	-- Crafting
	if s.kind == "seed" or s.kind == "craft" then
		text(side, "Craft", 24, Ui.COLORS.gold)
		for _, kind in Ships.ORDER do
			if Levels.craftBlock(s.kind, kind) == nil then
				local level = Levels.craftLevel(s.level, kind)
				local cost = Levels.craftCost(kind, level)
				local cr = row(side, 40)
				smallButton(cr, Ships.DEFS[kind].name, function()
					call("craft", s.id, kind)
				end, 120)
				Ui.label(`L{level} · {ProfileRules.costText(cost)}`, {
					Size = UDim2.new(1, -130, 1, 0),
					TextColor3 = Ui.COLORS.dim,
					TextWrapped = true,
					MaxText = 13,
					Parent = cr,
				})
			end
		end
		local q = p.queues[s.id]
		if q then
			local at = q.startedAt
			for i, item in q.items do
				local ends = at + item.duration
				at = ends
				local qr = row(side, 36)
				Ui.label(`{i}. {Ships.DEFS[item.kind].name} · {Ui.duration(ends - State.now())}`, {
					Size = UDim2.new(0.55, 0, 1, 0),
					MaxText = 14,
					Parent = qr,
				})
				smallButton(qr, "Cancel", function()
					call("cancelCraft", s.id, i)
				end, 80)
				if i == 1 then
					local sp = firstSpeedup()
					if sp then
						smallButton(qr, "Speed up", function()
							call("speedUp", "queue", s.id, nil, sp)
						end, 90)
					end
				end
			end
		end
	end

	-- Moving the ship
	local mr = row(side, 40)
	if def.main then
		smallButton(mr, "Split into new fleet", function()
			call("split", s.id)
		end, 190)
	elseif s.fleet then
		smallButton(mr, "To inventory", function()
			call("moveShip", s.id, nil)
		end, 130)
	end
end

local function fleetOptions()
	local p = profile()
	local info = fleetId and p.fleets[fleetId]
	if not info or not fleetId then
		return
	end
	local fid = fleetId
	local r1 = row(side, 40)
	smallButton(r1, "Save formation", function()
		local ok = call("setFormation", fid, draft)
		if ok then
			table.clear(draft)
		end
	end, 150)
	smallButton(r1, "Undo", function()
		table.clear(draft)
		drawGrid()
	end, 80)
	local r2 = row(side, 40)
	smallButton(r2, if info.autofill then "Autofill: on" else "Autofill: off", function()
		call("setAutofill", fid, not info.autofill)
	end, 130)
	for slot = 1, ProfileRules.PRESET_SLOTS do
		local r = row(side, 40)
		local has = p.presets[slot] ~= nil
		Ui.label(
			`Preset {slot}` .. (if has then "" else " (empty)"),
			{ Size = UDim2.new(0, 110, 1, 0), MaxText = 14, Parent = r }
		)
		smallButton(r, "Save", function()
			call("savePreset", slot, fid)
		end, 70)
		if has then
			smallButton(r, "Load", function()
				call("loadPreset", slot, fid)
			end, 70)
		end
	end
	local cooldown = info.cooldownUntil - State.now()
	if cooldown > 0 then
		text(side, `Cooling down: {Ui.duration(cooldown)}`, 22, Ui.COLORS.warn)
	end
end

local function inventory()
	local p = profile()
	local loose = ProfileRules.stragglers(p)
	text(side, `Ship inventory: {#loose} stragglers`, 26, Ui.COLORS.gold)
	text(
		side,
		"Stragglers fill empty spaces in fleets with autofill on. Send them to a fleet here.",
		40,
		Ui.COLORS.dim
	)
	local fleets = ProfileRules.fleetIds(p)
	for _, s in loose do
		local r = row(side, 38)
		Ui.label(
			`{Ships.DEFS[s.kind].name} L{s.level}`,
			{ Size = UDim2.new(0, 140, 1, 0), MaxText = 14, Parent = r }
		)
		for _, fid in fleets do
			smallButton(r, p.fleets[fid].name, function()
				call("moveShip", s.id, fid)
			end, 90)
		end
	end
end

function refresh()
	if not gui or not gui.Enabled then
		return
	end
	local p = profile()
	if not p then
		return
	end
	if fleetId and not p.fleets[fleetId] then
		fleetId = ProfileRules.fleetIds(p)[1]
		table.clear(draft)
	end
	-- Tabs: one per fleet, then the inventory.
	clearChildren(tabs)
	for _, fid in ProfileRules.fleetIds(p) do
		Ui.button(p.fleets[fid].name, function()
			fleetId = fid
			selectedShip = nil
			table.clear(draft)
			refresh()
		end, {
			Size = UDim2.new(0, 96, 1, 0),
			BackgroundColor3 = if fid == fleetId
				then Ui.COLORS.accent:Lerp(Ui.COLORS.panel, 0.4)
				else Ui.COLORS.panelLight,
			Parent = tabs,
		})
	end
	Ui.button("Inventory", function()
		fleetId = nil
		selectedShip = nil
		refresh()
	end, {
		Size = UDim2.new(0, 100, 1, 0),
		BackgroundColor3 = if fleetId == nil
			then Ui.COLORS.accent:Lerp(Ui.COLORS.panel, 0.4)
			else Ui.COLORS.panelLight,
		Parent = tabs,
	})
	Ui.label(`{ProfileRules.fleetCount(p)}/{ProfileRules.fleetCap(p)} fleets`, {
		Size = UDim2.new(0, 110, 1, 0),
		TextColor3 = Ui.COLORS.dim,
		MaxText = 14,
		Parent = tabs,
	})

	drawGrid()
	clearChildren(side)
	if fleetId then
		local s = selectedShip and p.ships[selectedShip]
		if s and s.fleet == fleetId then
			local mr = row(side, 44)
			smallButton(mr, "<", function()
				nudge(-1, 0, 0)
			end, 44)
			smallButton(mr, ">", function()
				nudge(1, 0, 0)
			end, 44)
			smallButton(mr, "^", function()
				nudge(0, -1, 0)
			end, 44)
			smallButton(mr, "v", function()
				nudge(0, 1, 0)
			end, 44)
			smallButton(mr, "Rotate", function()
				nudge(0, 0, 1)
			end, 80)
			shipMenu(s)
		else
			text(side, "Tap a ship on the grid to open its menu.", 24, Ui.COLORS.dim)
		end
		fleetOptions()
	else
		inventory()
	end
	side.CanvasSize = UDim2.fromOffset(
		0,
		(side:FindFirstChildOfClass("UIListLayout") :: UIListLayout).AbsoluteContentSize.Y + 20
	)
end

-- Lets the tutorial know the fleet screen was opened (set by TutorialCard's owner).
FleetScreen.opened = nil :: (() -> ())?

function FleetScreen.open(fid: string?)
	local hook = FleetScreen.opened
	if hook then
		hook()
	end
	fleetId = fid
	selectedShip = nil
	table.clear(draft)
	gui.Enabled = true
	refresh()
end

function FleetScreen.close()
	gui.Enabled = false
end

local function build()
	gui = Ui.make("ScreenGui", {
		Name = "SeedWarFleet",
		ResetOnSpawn = false,
		Enabled = false,
		DisplayOrder = 20,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local bg = Ui.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Ui.COLORS.bg,
		BackgroundTransparency = 0.04,
		Parent = gui,
	}, { Ui.pad(8) })
	tabs = Ui.make("Frame", {
		Size = UDim2.new(1, -60, 0, 40),
		BackgroundTransparency = 1,
		Parent = bg,
	}, {
		Ui.make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	Ui.button(
		"X",
		FleetScreen.close,
		{ Size = UDim2.fromOffset(48, 40), Position = UDim2.new(1, -48, 0, 0), Parent = bg }
	)

	-- Grid on the left (or top on tall phones), menu beside it.
	local body = Ui.make("Frame", {
		Size = UDim2.new(1, 0, 1, -48),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
		Parent = bg,
	})
	local left = Ui.make("Frame", {
		Size = UDim2.fromScale(0.5, 1),
		BackgroundTransparency = 1,
		Parent = body,
	})
	gridFrame = Ui.make("Frame", {
		Size = UDim2.new(1, 0, 1, -30),
		BackgroundColor3 = Ui.COLORS.panelLight,
		Parent = left,
	}, {
		Ui.make("UIAspectRatioConstraint", { AspectRatio = 1 }),
		Ui.make("UIGridLayout", {
			CellSize = UDim2.fromScale(1 / GRID - 0.004, 1 / GRID - 0.004),
			CellPadding = UDim2.fromScale(0.004, 0.004),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for y = 0, GRID - 1 do
		for x = 0, GRID - 1 do
			local cell = Ui.make("TextButton", {
				Text = "",
				AutoButtonColor = false,
				BorderSizePixel = 0,
				LayoutOrder = y * GRID + x,
				BackgroundColor3 = Ui.COLORS.panel,
				TextColor3 = Color3.new(0, 0, 0),
				Font = Enum.Font.GothamBold,
				TextScaled = true,
				Parent = gridFrame,
			})
			cell.Activated:Connect(function()
				local id = shipAt(x, y)
				if id then
					selectedShip = id
				elseif selectedShip then
					-- Tap an empty cell to move the selected ship there.
					for _, s in draftFleet().ships do
						if s.id == selectedShip then
							draft[s.id] = { x, y, s.rot }
						end
					end
				end
				refresh()
			end)
			cells[y * GRID + x] = cell
		end
	end
	status = Ui.label("", {
		Size = UDim2.new(1, 0, 0, 26),
		Position = UDim2.new(0, 0, 1, -26),
		TextWrapped = true,
		MaxText = 14,
		Parent = left,
	})
	side = Ui.make("ScrollingFrame", {
		Size = UDim2.new(0.5, -8, 1, 0),
		Position = UDim2.new(0.5, 8, 0, 0),
		BackgroundTransparency = 1,
		ScrollBarThickness = 6,
		CanvasSize = UDim2.new(),
		Parent = body,
	}, { Ui.make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }) })
end

function FleetScreen.init()
	build()
	State.changed:connect(function(what)
		if what == "profile" then
			refresh()
		end
	end)
end

function FleetScreen.start()
	-- Keep timers in the menu counting down.
	while true do
		task.wait(1)
		if gui.Enabled and selectedShip then
			refresh()
		end
	end
end

return FleetScreen
