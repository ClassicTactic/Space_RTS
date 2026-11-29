--!strict
-- Says hello to the server, builds the map from the galaxy seed and keeps State up to date
-- from the server's pushes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GalaxyRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Galaxy"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)

local Session = {}

function Session.init()
	Net.on(Net.PUSHES.fleet, function(view)
		State.fleets[view.id] = view
		State.changed:fire("fleet", view.id)
	end)
	Net.on(Net.PUSHES.fleetGone, function(data)
		State.fleets[data.id] = nil
		if State.selected and State.selected.kind == "fleet" and State.selected.id == data.id then
			State.select(nil)
		end
		State.changed:fire("fleet", data.id)
	end)
	Net.on(Net.PUSHES.planet, function(view)
		State.planets[view.id] = view
		State.changed:fire("planet", view.id)
	end)
	Net.on(Net.PUSHES.profile, function(profile)
		State.profile = profile
		State.changed:fire("profile")
	end)
	Net.on(Net.PUSHES.toast, function(text)
		State.say(text)
	end)
end

function Session.start()
	local hello
	for attempt = 1, 10 do
		local ok, result = Net.request("hello")
		if ok then
			hello = result
			break
		end
		task.wait(math.min(5, attempt))
	end
	if not hello then
		State.say("Couldn't reach the server. Please rejoin.")
		return
	end
	State.userId = hello.userId
	State.seed = hello.seed
	State.version = hello.version
	State.home = hello.home
	State.profile = hello.profile
	State.map = GalaxyRules.generate(hello.seed)
	State.idx = GalaxyRules.index(State.map)
	for _, f in hello.fleets do
		State.fleets[f.id] = f
	end
	State.ready = true
	State.changed:fire("ready")
end

return Session
