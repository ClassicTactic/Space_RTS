--!strict
-- The one server start-up script. Every system is a ModuleScript in Systems/.
-- Start-up runs in two phases: init() on every system first (wire things up, create remotes),
-- then start() on every system (long-running work). See the build plan.
-- A system can set `order` (default 10) when it must init before others; lower goes first.

local Systems = script:WaitForChild("Systems")

type System = { order: number?, init: (() -> ())?, start: (() -> ())?, name: string }

local loaded: { System } = {}
for _, child in Systems:GetChildren() do
	if child:IsA("ModuleScript") then
		local system = (require :: any)(child)
		system.name = child.Name
		table.insert(loaded, system)
	end
end

table.sort(loaded, function(a, b)
	local oa, ob = a.order or 10, b.order or 10
	if oa ~= ob then
		return oa < ob
	end
	return a.name < b.name
end)

for _, system in loaded do
	local init = system.init
	if init then
		init()
	end
end

for _, system in loaded do
	local start = system.start
	if start then
		task.spawn(start)
	end
end
