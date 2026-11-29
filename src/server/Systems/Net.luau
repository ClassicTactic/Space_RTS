--!strict
-- The one door from phones into the server. Every request is rate limited, its arguments are
-- checked against shared/Net, and only then is it passed to the system that registered it.
-- Handlers return a result, or raise an error with a message for the player.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

type Handler = (player: Player, ...any) -> any

local Net = {}

Net.order = 0

-- Fired with (player, action, ...args) after a request succeeds (tutorial, stats).
Net.done = Signal.new()

local handlers: { [string]: Handler } = {}
local buckets: { [Player]: { tokens: number, at: number } } = {}
local pushEvent: RemoteEvent

-- A friendly error the phone can show. Anything else is logged and hidden from players.
local USER_ERROR = "!"

function Net.fail(message: string): never
	error(USER_ERROR .. message, 0)
end

function Net.on(action: string, fn: Handler)
	assert(NetDefs.ACTIONS[action], `unknown action {action}; add it to shared/Net`)
	assert(not handlers[action], `{action} registered twice`)
	handlers[action] = fn
end

function Net.push(player: Player, kind: string, data: any)
	pushEvent:FireClient(player, kind, data)
end

function Net.pushAll(kind: string, data: any)
	pushEvent:FireAllClients(kind, data)
end

local function finite(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function isInt(v: any): boolean
	return finite(v) and v == math.floor(v) and math.abs(v) < 2 ^ 31
end

local function shortString(v: any, max: number): boolean
	return type(v) == "string" and #v <= max and utf8.len(v) ~= nil
end

local function plainList(v: any, check: (any) -> boolean): boolean
	if type(v) ~= "table" then
		return false
	end
	local n = 0
	for k, x in v do
		n += 1
		if type(k) ~= "number" or n > 64 or not check(x) then
			return false
		end
	end
	return n == #v
end

local CHECKS: { [string]: (any) -> boolean } = {
	int = isInt,
	num = finite,
	bool = function(v)
		return type(v) == "boolean"
	end,
	str = function(v)
		return shortString(v, 200)
	end,
	text = function(v)
		return shortString(v, 1000)
	end,
	id = function(v)
		return shortString(v, 40)
	end,
	ints = function(v)
		return plainList(v, isInt)
	end,
	ids = function(v)
		return plainList(v, function(x)
			return shortString(x, 40)
		end)
	end,
	table = function(v)
		return type(v) == "table" and getmetatable(v) == nil
	end,
}

local function argsOk(shape: { string }, args: { any }, count: number): boolean
	if count > #shape then
		return false
	end
	for i, want in shape do
		local v = args[i]
		local optional = string.sub(want, -1) == "?"
		local kind = if optional then string.sub(want, 1, -2) else want
		if v == nil then
			if not optional then
				return false
			end
		elseif not CHECKS[kind](v) then
			return false
		end
	end
	return true
end

local function takeToken(player: Player): boolean
	local now = os.clock()
	local b = buckets[player]
	if not b then
		b = { tokens = NetDefs.BURST, at = now }
		buckets[player] = b
	end
	b.tokens = math.min(NetDefs.BURST, b.tokens + (now - b.at) * NetDefs.REFILL_PER_SEC)
	b.at = now
	if b.tokens < 1 then
		return false
	end
	b.tokens -= 1
	return true
end

local function onRequest(player: Player, action: any, ...: any): (boolean, any)
	if type(action) ~= "string" then
		return false, "Bad request"
	end
	if not takeToken(player) then
		return false, "Slow down a little"
	end
	local shape = NetDefs.ACTIONS[action]
	local handler = handlers[action]
	if not shape or not handler then
		return false, "Unknown request"
	end
	local args = table.pack(...)
	if not argsOk(shape, args, args.n) then
		return false, "Bad request"
	end
	local ok, result = pcall(handler, player, table.unpack(args, 1, args.n))
	if ok then
		Net.done:fire(player, action, table.unpack(args, 1, args.n))
		return true, result
	end
	local msg = tostring(result)
	if string.sub(msg, 1, 1) == USER_ERROR then
		return false, string.sub(msg, 2)
	end
	warn(`[Net] {action} from {player.UserId} failed: {msg}`)
	return false, "Something went wrong"
end

function Net.init()
	local folder = Instance.new("Folder")
	folder.Name = NetDefs.FOLDER
	local request = Instance.new("RemoteFunction")
	request.Name = NetDefs.REQUEST
	request.Parent = folder
	pushEvent = Instance.new("RemoteEvent")
	pushEvent.Name = NetDefs.PUSH
	pushEvent.Parent = folder
	request.OnServerInvoke = onRequest
	folder.Parent = ReplicatedStorage
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
	end)
end

return Net
