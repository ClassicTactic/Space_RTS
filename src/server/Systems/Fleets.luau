--!strict
-- Requests about a player's own ships: crafting, upgrades, aura hulls, speed-ups, shields,
-- formations, presets, splitting fleets and the ship inventory. The rules live in
-- shared/Rules/Profile; this system checks ownership, applies them and keeps the map in step.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Ships = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Ships"))
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))
local Grid = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Grid"))
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local Movement = require(script.Parent.Movement)
local PlayerData = require(script.Parent.PlayerData)
local Economy = require(script.Parent.Economy)

local Fleets = {}

local function profileOf(player: Player): any
	local p = PlayerData.get(player.UserId)
	if not p then
		Net.fail("Still loading, try again")
	end
	return p
end

-- Runs a rule that returns an error message or nil, then pushes the change.
local function apply(player: Player, fn: (p: any, now: number) -> string?): boolean
	local p = profileOf(player)
	local now = Galaxy.now()
	ProfileRules.settle(p, now)
	Economy.settle(p, now)
	local err = fn(p, now)
	if err then
		Net.fail(err)
	end
	PlayerData.syncFleets(p)
	PlayerData.changed(p.userId)
	return true
end

local function ownFleet(p: any, fid: string)
	if not p.fleets[fid] then
		Net.fail("That isn't your fleet")
	end
end

-- Places a newly split fleet on a free tile next to the fleet it came from.
local function placeSplit(p: any, newFid: string, fromFid: string?)
	local from = fromFid and Galaxy.fleets[fromFid]
	local x, y
	if from then
		for _, d in Grid.ALL do
			if Galaxy.free(from.x + d[1], from.y + d[2]) then
				x, y = from.x + d[1], from.y + d[2]
				break
			end
		end
		if not x then
			x, y = Galaxy.freeTileNear(from.x, from.y, 6)
		end
	end
	local info = p.fleets[newFid]
	info.x, info.y = x, y
	info.charges = { full = World.NEW_FLEET_CHARGES, fillingSince = Galaxy.now() }
end

function Fleets.init()
	Net.on("craft", function(player, crafterId: string, kind: string)
		return apply(player, function(p, now)
			return ProfileRules.craft(p, crafterId, kind, now)
		end)
	end)
	Net.on("cancelCraft", function(player, crafterId: string, index: number)
		return apply(player, function(p, now)
			return ProfileRules.cancelCraft(p, crafterId, index, now)
		end)
	end)
	Net.on("upgrade", function(player, shipId: string)
		return apply(player, function(p, now)
			return ProfileRules.upgrade(p, shipId, now)
		end)
	end)
	Net.on("cancelUpgrade", function(player, shipId: string)
		return apply(player, function(p)
			return ProfileRules.cancelUpgrade(p, shipId)
		end)
	end)
	Net.on("upgradeAll", function(player, fid: string, kind: string)
		local started = 0
		apply(player, function(p, now)
			ownFleet(p, fid)
			if not Ships.DEFS[kind] then
				return "Unknown ship"
			end
			started = ProfileRules.upgradeAll(p, fid, kind, now)
			return if started == 0 then "None of those ships can upgrade right now" else nil
		end)
		return started
	end)
	Net.on("setAura", function(player, shipId: string, hull: number, aura: string)
		return apply(player, function(p)
			return ProfileRules.setAura(p, shipId, hull, aura)
		end)
	end)
	Net.on("auraUpgrade", function(player, shipId: string, hull: number)
		return apply(player, function(p, now)
			return ProfileRules.auraUpgrade(p, shipId, hull, now)
		end)
	end)
	Net.on("speedUp", function(player, target: string, id: string, hull: number?, minutes: number)
		return apply(player, function(p, now)
			return ProfileRules.speedUp(p, target, id, hull, minutes, now)
		end)
	end)
	Net.on("useShield", function(player, minutes: number)
		return apply(player, function(p, now)
			return ProfileRules.useShield(p, minutes, now)
		end)
	end)
	Net.on("moveShip", function(player, shipId: string, toFleet: string?)
		return apply(player, function(p)
			return ProfileRules.moveShip(p, shipId, toFleet)
		end)
	end)
	Net.on("split", function(player, shipId: string)
		local made: string? = nil
		apply(player, function(p, now)
			local s = p.ships[shipId]
			local from = s and s.fleet
			local fid, err = ProfileRules.split(p, shipId, now)
			if fid then
				made = fid
				placeSplit(p, fid, from)
			end
			return err
		end)
		return made
	end)
	Net.on("setFormation", function(player, fid: string, layout: { [any]: any })
		-- Shape check: { [shipId] = { x, y, rot } } with small whole numbers.
		local clean: { [string]: { number } } = {}
		local n = 0
		for k, v in layout do
			n += 1
			if n > 64 or type(k) ~= "string" or #k > 40 or type(v) ~= "table" then
				Net.fail("Bad formation")
			end
			local x, y, rot = v[1], v[2], v[3]
			for _, c in { x, y, rot } do
				if type(c) ~= "number" or c ~= math.floor(c) or c < 0 or c > 63 then
					Net.fail("Bad formation")
				end
			end
			clean[k] = { x, y, rot }
		end
		return apply(player, function(p)
			ownFleet(p, fid)
			return ProfileRules.setFormation(p, fid, clean)
		end)
	end)
	Net.on("setAutofill", function(player, fid: string, on: boolean)
		return apply(player, function(p)
			ownFleet(p, fid)
			p.fleets[fid].autofill = on
			if on then
				ProfileRules.autofill(p)
			end
			return nil
		end)
	end)
	Net.on("savePreset", function(player, slot: number, fid: string)
		return apply(player, function(p)
			ownFleet(p, fid)
			return ProfileRules.savePreset(p, slot, fid)
		end)
	end)
	Net.on("loadPreset", function(player, slot: number, fid: string)
		return apply(player, function(p)
			ownFleet(p, fid)
			return ProfileRules.loadPreset(p, slot, fid)
		end)
	end)

	-- Folding cancels craft ships' current crafts (GDD: only folding does, not tile moves).
	Movement.folded:connect(function(f, emergency)
		if f.kind ~= "player" or emergency then
			return
		end
		local p = PlayerData.get(f.owner)
		if p and p.fleets[f.id] then
			ProfileRules.cancelCurrentCrafts(p, f.id, Galaxy.now())
			PlayerData.changed(p.userId)
		end
	end)
end

return Fleets
