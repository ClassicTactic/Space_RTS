--!strict
-- Moving fleets tile by tile and folding them. A move is stored as a path and start time;
-- this system walks each moving fleet's tile forward as the clock passes, stops it if
-- something steps into its way (then finds a new path), and fires signals other systems
-- hook into (raiders attacking a fleet that ends its move next to them, crafts cancelled by a fold).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local Path = (require :: any)(Rules:WaitForChild("Path"))
local Grid = (require :: any)(Rules:WaitForChild("Grid"))
local Timers = (require :: any)(Rules:WaitForChild("Timers"))
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

type MapFleet = Galaxy.MapFleet

local Movement = {}

Movement.arrived = Signal.new()
Movement.stepped = Signal.new()
Movement.folded = Signal.new() -- fleet, emergency

-- Other systems can veto a move or fold (e.g. a fleet locked in a battle).
Movement.canAct = nil :: ((f: MapFleet) -> string?)?

local moving: { [string]: MapFleet } = {}

local function ownFleet(player: Player, fleetId: string): MapFleet
	local f = Galaxy.fleets[fleetId]
	if not f or f.owner ~= player.UserId or f.kind ~= "player" then
		Net.fail("That isn't your fleet")
	end
	-- The player is here now, so this server moves their fleets.
	f.remote = nil
	local check = Movement.canAct
	if check then
		local why = check(f :: MapFleet)
		if why then
			Net.fail(why)
		end
	end
	return f :: MapFleet
end

function Movement.halt(f: MapFleet)
	if f.move then
		f.move = nil
		f.dest = nil
		moving[f.id] = nil
		Galaxy.fleetChanged(f)
	end
end

-- Starts a fleet towards (x, y). Returns an error message instead of raising.
function Movement.go(f: MapFleet, x: number, y: number): string?
	if not Grid.inside(x, y) or Galaxy.solid(x, y) then
		return "Fleets can't go there"
	end
	if f.x == x and f.y == y then
		Movement.halt(f)
		return nil
	end
	local other = Galaxy.occupant(x, y)
	if other and other.id ~= f.id then
		return "Another fleet is on that tile"
	end
	local path = Path.find(f.x, f.y, x, y, Galaxy.blockedFor(f))
	if not path then
		return "No path there. Try folding instead"
	end
	f.move = { from = { f.x, f.y }, path = path, startedAt = Galaxy.now() }
	f.dest = { x, y }
	f.stepsTaken = 0
	moving[f.id] = f
	Galaxy.fleetChanged(f)
	return nil
end

-- Places a fleet straight onto a tile. `emergency` folds (after a seed ship defeat) are free.
function Movement.fold(f: MapFleet, x: number, y: number, emergency: boolean): string?
	if not Galaxy.free(x, y) then
		return "That tile is blocked"
	end
	if not emergency then
		local charges = Timers.spendCharge(f.charges, Galaxy.now(), World.FOLD_CHARGES, World.FOLD_RECHARGE)
		if not charges then
			return "No fold charges left"
		end
		f.charges = charges
	end
	local oldChunk = Grid.chunkKey(Grid.chunkOf(f.x, f.y))
	f.move = nil
	f.dest = nil
	moving[f.id] = nil
	Galaxy.setTile(f, x, y)
	Galaxy.fleetChanged(f, oldChunk)
	Movement.folded:fire(f, emergency)
	Movement.arrived:fire(f)
	return nil
end

-- Fleets moved by another server: walk their tiles forward so paths here go around them,
-- but leave re-pathing and arrival to the server that moves them.
local function advanceRemote(f: MapFleet, now: number)
	local m = f.move
	if not m or not Galaxy.fleets[f.id] then
		moving[f.id] = nil
		return
	end
	local due = Path.stepsDone(m, now)
	local taken = f.stepsTaken or 0
	while taken < due do
		local s = m.path[taken + 1]
		local occupant = Galaxy.occupant(s[1], s[2])
		if occupant and occupant.id ~= f.id then
			break
		end
		Galaxy.setTile(f, s[1], s[2])
		taken += 1
	end
	f.stepsTaken = taken
	if taken >= #m.path then
		moving[f.id] = nil
	end
end

-- Starts following a fleet another server moves.
function Movement.trackRemote(f: MapFleet)
	if f.move then
		moving[f.id] = f
	else
		moving[f.id] = nil
	end
end

local function advance(f: MapFleet, now: number)
	if f.remote then
		advanceRemote(f, now)
		return
	end
	local m = f.move
	if not m then
		moving[f.id] = nil
		return
	end
	local due = Path.stepsDone(m, now)
	local taken = f.stepsTaken or 0
	local oldChunk = Grid.chunkKey(Grid.chunkOf(f.x, f.y))
	while taken < due do
		local nextStep = m.path[taken + 1]
		local occupant = Galaxy.occupant(nextStep[1], nextStep[2])
		if occupant and occupant.id ~= f.id then
			-- Something moved into the way: find a new path from here, or stop.
			local dest = f.dest
			f.move = nil
			moving[f.id] = nil
			if dest then
				local why = Movement.go(f, dest[1], dest[2])
				if why then
					f.dest = nil
					Galaxy.fleetChanged(f, oldChunk)
					Movement.arrived:fire(f)
				end
			end
			return
		end
		Galaxy.setTile(f, nextStep[1], nextStep[2])
		taken += 1
		f.stepsTaken = taken
		Movement.stepped:fire(f)
	end
	local newChunk = Grid.chunkKey(Grid.chunkOf(f.x, f.y))
	if taken >= #m.path then
		f.move = nil
		f.dest = nil
		moving[f.id] = nil
		Galaxy.fleetChanged(f, oldChunk)
		Movement.arrived:fire(f)
	elseif newChunk ~= oldChunk then
		Galaxy.fleetChanged(f, oldChunk)
	end
end

function Movement.init()
	Galaxy.remoteMoved:connect(Movement.trackRemote)
	Net.on("move", function(player: Player, fleetId: string, x: number, y: number)
		local f = ownFleet(player, fleetId)
		local why = Movement.go(f, x, y)
		if why then
			Net.fail(why)
		end
		return Galaxy.fleetView(f)
	end)
	Net.on("stop", function(player: Player, fleetId: string)
		Movement.halt(ownFleet(player, fleetId))
		return true
	end)
	Net.on("fold", function(player: Player, fleetId: string, x: number, y: number)
		local f = ownFleet(player, fleetId)
		local why = Movement.fold(f, x, y, false)
		if why then
			Net.fail(why)
		end
		return Galaxy.fleetView(f)
	end)
end

local acc = 0
function Movement.start()
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.25 then
			return
		end
		acc = 0
		local now = Galaxy.now()
		for _, f in table.clone(moving) do
			advance(f, now)
		end
	end)
end

return Movement
