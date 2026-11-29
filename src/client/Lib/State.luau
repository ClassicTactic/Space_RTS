--!strict
-- What the phone knows about the game right now, shared by every controller.
-- The map itself is rebuilt from the galaxy seed; the server only sends what changed.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

export type Selection = {
	kind: string, -- "fleet" | "planet" | "moon" | "tile"
	id: any,
	x: number,
	y: number,
}

local State = {}

State.ready = false
State.userId = 0
State.seed = 0
State.map = nil :: any
State.idx = nil :: any
State.home = nil :: any
State.version = ""

State.fleets = {} :: { [string]: any } -- fleet views from the server, by id
State.planets = {} :: { [number]: any } -- planet changes from the server, by id
State.moons = {} :: { [number]: number } -- moon HP, by id
State.profile = nil :: any

State.selected = nil :: Selection?
State.mode = "idle" -- "idle" | "move" | "fold": what the next map tap does

State.changed = Signal.new() -- (what: string)
State.toast = Signal.new() -- (text: string)

-- Clock offset so the phone's idea of "now" matches the server's.
function State.now(): number
	return workspace:GetServerTimeNow()
end

function State.select(sel: Selection?)
	State.selected = sel
	State.mode = "idle"
	State.changed:fire("selection")
end

function State.setMode(mode: string)
	State.mode = mode
	State.changed:fire("mode")
end

function State.say(text: string)
	State.toast:fire(text)
end

function State.myFleets(): { any }
	local out = {}
	for _, f in State.fleets do
		if f.owner == State.userId and f.kind == "player" then
			table.insert(out, f)
		end
	end
	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end

return State
