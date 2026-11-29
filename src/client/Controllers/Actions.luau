--!strict
-- The buttons that appear for whatever is selected on the map: open a fleet, engage an
-- enemy fleet, attack a planet, raid a moon. The server checks every rule again.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Grid = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Grid"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local Hud = require(script.Parent.Hud)
local WorldView = require(script.Parent.WorldView)
local FleetScreen = require(script.Parent.FleetScreen)
local Panels = require(script.Parent.Panels)
local TutorialCard = require(script.Parent.TutorialCard)

local Actions = {}

-- Hostile requests confirm first while a shield is up.
local function hostile(action: string, ...: any)
	local args = table.pack(...)
	Panels.beforeHostile(function()
		task.spawn(function()
			local ok, result = Net.request(action, table.unpack(args, 1, args.n))
			if not ok then
				State.say(result)
			end
		end)
	end)
end

local function call(action: string, ...: any)
	local args = table.pack(...)
	task.spawn(function()
		local ok, result = Net.request(action, table.unpack(args, 1, args.n))
		if not ok then
			State.say(result)
		end
	end)
end

-- My fleets standing on a tile that touches (x, y) edge to edge.
local function myFleetsTouching(x: number, y: number): { any }
	local out = {}
	for _, f in State.myFleets() do
		local fx, fy = WorldView.fleetTile(f)
		if not f.move and Grid.edgeTouching(fx, fy, x, y) then
			table.insert(out, f)
		end
	end
	return out
end

-- My fleets within `range` tiles of a planet's block.
local function myFleetsNearPlanet(planet: any, range: number): { any }
	local out = {}
	for _, f in State.myFleets() do
		local fx, fy = WorldView.fleetTile(f)
		local dx = math.max(planet.x - fx, 0, fx - (planet.x + planet.size - 1))
		local dy = math.max(planet.y - fy, 0, fy - (planet.y + planet.size - 1))
		if not f.move and math.max(dx, dy) <= range then
			table.insert(out, f)
		end
	end
	return out
end

local function forSelection(sel: any): { { any } }
	local out = {}
	if sel.kind == "fleet" then
		local f = State.fleets[sel.id]
		if not f then
			return out
		end
		if f.owner == State.userId and f.kind == "player" then
			table.insert(out, {
				"Fleet",
				function()
					FleetScreen.open(f.id)
				end,
			})
		else
			local fx, fy = WorldView.fleetTile(f)
			local mine = myFleetsTouching(fx, fy)
			if #mine > 0 then
				table.insert(out, {
					"Engage",
					function()
						hostile("engage", mine[1].id, f.id)
					end,
					Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.4),
				})
			end
		end
	elseif sel.kind == "planet" then
		local planet = State.map.planets[sel.id]
		local view = State.planets[sel.id]
		if not (view and view.owner == State.userId) then
			local near = myFleetsNearPlanet(planet, 2)
			if #near > 0 then
				table.insert(out, {
					"Attack",
					function()
						Panels.beforeHostile(function()
							for _, f in near do
								call("attackPlanet", f.id, planet.id)
							end
						end)
					end,
					Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.4),
				})
				table.insert(out, {
					"Stop",
					function()
						for _, f in near do
							call("stopAttack", f.id)
						end
					end,
				})
			end
		end
	elseif sel.kind == "moon" then
		local m = State.map.moons[sel.id]
		local mine = myFleetsTouching(m.x, m.y)
		if #mine > 0 then
			table.insert(out, {
				"Raid",
				function()
					call("raidMoon", mine[1].id, m.id)
				end,
				Ui.COLORS.warn:Lerp(Ui.COLORS.panelLight, 0.5),
			})
		end
	end
	return out
end

function Actions.init()
	table.insert(Hud.extraActions, forSelection)
	FleetScreen.opened = function()
		TutorialCard.report("openedFleet")
	end
	Panels.sheetOpened = function(name)
		if name == "inbox" then
			TutorialCard.report("openedInbox")
		end
	end
end

return Actions
