--!strict
-- The one server start-up script. Every system is a ModuleScript in Systems/.
-- Start-up runs in two phases: init() on every system first (wire things up, create remotes),
-- then start() on every system (long-running work). See the build plan.

local Systems = script:WaitForChild("Systems")

local loaded: { [string]: any } = {}
for _, child in Systems:GetChildren() do
	if child:IsA("ModuleScript") then
		loaded[child.Name] = (require :: any)(child)
	end
end

for _, system in loaded do
	if typeof(system.init) == "function" then
		system.init()
	end
end

for _, system in loaded do
	if typeof(system.start) == "function" then
		task.spawn(system.start)
	end
end
