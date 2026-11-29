--!strict
-- Sends every player to a server running their galaxy. A server runs the galaxy of the first
-- player who joins it (or the one it was reserved for). Players of another galaxy are
-- teleported to a server of theirs, found in a short-lived registry of running servers,
-- or to a newly reserved server when none has room. In Studio everyone stays.

local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)
local Directory = require(script.Parent.Parent.Lib.Directory)

local Router = {}

Router.REGISTRY = "SeedWarServers"
Router.TTL = 120
Router.REFRESH = 30

local registry: MemoryStoreSortedMap? = nil
local myCode: string? = nil -- reserved server access code, if this is a reserved server
local opening = false

local function getRegistry(): MemoryStoreSortedMap?
	if registry then
		return registry
	end
	local ok, map = pcall(MemoryStoreService.GetSortedMap, MemoryStoreService, Router.REGISTRY)
	if ok then
		registry = map
	end
	return registry
end

local function jobId(): string
	return if game.JobId ~= "" then game.JobId else "studio"
end

local function register()
	local map = getRegistry()
	if not map or not Galaxy.loaded then
		return
	end
	pcall(function()
		map:SetAsync(`{Galaxy.id}:{jobId()}`, {
			job = jobId(),
			code = myCode,
			players = #Players:GetPlayers(),
			max = Players.MaxPlayers,
		}, Router.TTL)
	end)
end

-- A server of galaxy `gid` with room, from the registry.
local function findServer(gid: number): { [string]: any }?
	local map = getRegistry()
	if not map then
		return nil
	end
	local ok, items = pcall(function()
		return map:GetRangeAsync(Enum.SortDirection.Ascending, 50, `{gid}:`, `{gid};`)
	end)
	if not ok or type(items) ~= "table" then
		return nil
	end
	for _, item in items do
		local v = item.value
		if v.job ~= jobId() and v.players < (v.max or 50) - 2 then
			return v
		end
	end
	return nil
end

local function teleport(player: Player, gid: number): boolean
	local options = Instance.new("TeleportOptions")
	local target = findServer(gid)
	local code: string? = nil
	if target and target.code then
		options.ReservedServerAccessCode = target.code
		code = target.code
	elseif target then
		options.ServerInstanceId = target.job
	else
		local ok, reserved = pcall(TeleportService.ReserveServer, TeleportService, game.PlaceId)
		if not ok then
			return false
		end
		code = reserved :: string
		options.ReservedServerAccessCode = reserved :: string
	end
	options:SetTeleportData({ galaxy = gid, code = code })
	local ok, err = pcall(TeleportService.TeleportAsync, TeleportService, game.PlaceId, { player }, options)
	if not ok then
		warn(`[Router] teleport to galaxy {gid} failed: {err}`)
	end
	return ok
end

-- Decides where a player plays. Returns true if they stay on this server.
function Router.route(player: Player, p: any): boolean
	if not p.galaxy then
		local entry = Directory.assign()
		p.galaxy = if entry then entry.id else 1
	end
	local gid = p.galaxy
	if not Galaxy.loaded then
		while opening do
			task.wait(0.1)
		end
		if not Galaxy.loaded then
			opening = true
			local entry = Directory.get(gid)
			Galaxy.open(gid, if entry then entry.seed else Directory.FIRST_SEED)
			opening = false
			register()
		end
	end
	if Galaxy.id == gid then
		return true
	end
	if RunService:IsStudio() then
		warn(`[Router] player is in galaxy {gid} but this test server runs {Galaxy.id}; keeping them here`)
		return true
	end
	return not teleport(player, gid)
end

function Router.init()
	PlayerData.route = Router.route
	Players.PlayerAdded:Connect(function(player)
		local data = player:GetJoinData()
		local td = data and data.TeleportData
		if type(td) == "table" and type(td.code) == "string" and game.PrivateServerId ~= "" then
			myCode = td.code
		end
	end)
end

function Router.start()
	while true do
		register()
		task.wait(Router.REFRESH)
	end
end

return Router
