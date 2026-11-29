--!strict
-- The phone's side of shared/Net: send a request and wait for its answer, or listen for pushes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NetDefs = (require :: any)(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

local folder = ReplicatedStorage:WaitForChild(NetDefs.FOLDER)
local request = folder:WaitForChild(NetDefs.REQUEST) :: RemoteFunction
local push = folder:WaitForChild(NetDefs.PUSH) :: RemoteEvent

local Net = {}

Net.PUSHES = NetDefs.PUSHES

local listeners: { [string]: { (any) -> () } } = {}

push.OnClientEvent:Connect(function(kind: string, data: any)
	for _, fn in listeners[kind] or {} do
		task.spawn(fn, data)
	end
end)

-- Returns (true, result) or (false, message for the player).
function Net.request(action: string, ...: any): (boolean, any)
	assert(NetDefs.ACTIONS[action], `unknown action {action}`)
	local ok, a, b = pcall(request.InvokeServer, request, action, ...)
	if not ok then
		return false, "Connection problem, try again"
	end
	return a, b
end

function Net.on(kind: string, fn: (any) -> ())
	local list = listeners[kind]
	if not list then
		list = {}
		listeners[kind] = list
	end
	table.insert(list, fn)
end

return Net
