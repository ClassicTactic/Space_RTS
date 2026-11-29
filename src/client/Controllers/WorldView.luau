--!strict
-- Draws the map around the camera: the ground of each chunk, planets, moons, fleets and the
-- black hole. Chunks load as the camera moves and unload behind it, and the server is told
-- which chunks to send changes for. Taps on the map select things or give move/fold orders.

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = Shared:WaitForChild("Rules")
local Grid = (require :: any)(Rules:WaitForChild("Grid"))
local Path = (require :: any)(Rules:WaitForChild("Path"))
local GalaxyRules = (require :: any)(Rules:WaitForChild("Galaxy"))
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))
local Layers = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Layers"))

local Lib = script.Parent.Parent.Lib
local Iso = require(Lib.Iso)
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local CameraRig = require(script.Parent.CameraRig)

local WorldView = {}

local T = Iso.TILE
local CHUNK = World.CHUNK_TILES

-- Ground colour per layer, darker on the rim and warmer toward the core.
local BLACK_HOLE_GROUND = Color3.fromRGB(4, 2, 8)
local LAYER_GROUND = {
	Color3.fromRGB(16, 20, 34),
	Color3.fromRGB(18, 22, 40),
	Color3.fromRGB(22, 24, 48),
	Color3.fromRGB(28, 24, 54),
	Color3.fromRGB(38, 24, 56),
	Color3.fromRGB(52, 24, 52),
}

local root: Folder
local folders: { [string]: Folder } = {}

type ChunkParts = { parts: { Instance } }
local chunks: { [number]: ChunkParts } = {}
local planetParts: { [number]: { body: BasePart, ring: BasePart } } = {}
local fleetParts: { [string]: { body: BasePart, label: BillboardGui } } = {}
local marks: { Instance } = {}

local function part(props: { [string]: any }, parent: Instance): BasePart
	local p = Ui.make("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Material = Enum.Material.SmoothPlastic,
		TopSurface = Enum.SurfaceType.Smooth,
		BottomSurface = Enum.SurfaceType.Smooth,
	})
	for k, v in props do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function ownerColor(owner: number?): Color3?
	if not owner then
		return nil
	elseif owner == State.userId then
		return Ui.COLORS.good
	end
	return Ui.COLORS.bad
end

local function refreshPlanet(id: number)
	local parts = planetParts[id]
	if not parts then
		return
	end
	local view = State.planets[id]
	local color = ownerColor(view and view.owner)
	parts.ring.Transparency = if color then 0.15 else 1
	if color then
		parts.ring.Color = color
	end
end

local function buildPlanet(p: any, list: { Instance })
	local d = p.size * T
	local mid = Vector3.new((p.x - 1) * T + d / 2, 0, (p.y - 1) * T + d / 2)
	local body = part({
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(d * 0.86, d * 0.86, d * 0.86),
		Position = mid + Vector3.new(0, d * 0.43, 0),
		Color = Ui.RESOURCE_COLORS[p.specialty],
		Material = if p.layer >= Layers.COLOSSI then Enum.Material.Neon else Enum.Material.SmoothPlastic,
	}, folders.Planets)
	body.Name = `Planet{p.id}`
	local ring = part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, d * 1.05, d * 1.05),
		CFrame = CFrame.new(mid + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Neon,
		Transparency = 1,
	}, folders.Planets)
	planetParts[p.id] = { body = body, ring = ring }
	table.insert(list, body)
	table.insert(list, ring)
	refreshPlanet(p.id)
end

local function buildChunk(ck: number)
	local cx, cy = ck % 256, ck // 256
	local list: { Instance } = {}
	local midX, midY = cx * CHUNK + CHUNK / 2, cy * CHUNK + CHUNK / 2
	local layer = Grid.layerAt(math.floor(midX), math.floor(midY))
	local ground = part({
		Size = Vector3.new(CHUNK * T, 0.4, CHUNK * T),
		Position = Vector3.new(cx * CHUNK * T + CHUNK * T / 2, -0.3, cy * CHUNK * T + CHUNK * T / 2),
		Color = if layer == 0 then BLACK_HOLE_GROUND else LAYER_GROUND[layer] or LAYER_GROUND[1],
	}, folders.Ground)
	table.insert(list, ground)
	for _, id in State.idx.byChunk[ck] or {} do
		buildPlanet(State.map.planets[id], list)
	end
	for _, id in State.idx.moonsByChunk[ck] or {} do
		local m = State.map.moons[id]
		local moon = part({
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(T * 0.6, T * 0.6, T * 0.6),
			Position = Iso.centre(m.x, m.y) + Vector3.new(0, T * 0.3, 0),
			Color = Color3.fromRGB(200, 200, 210),
		}, folders.Moons)
		moon.Name = `Moon{m.id}`
		table.insert(list, moon)
	end
	chunks[ck] = { parts = list }
end

local function dropChunk(ck: number)
	local c = chunks[ck]
	if not c then
		return
	end
	for _, inst in c.parts do
		inst:Destroy()
	end
	for _, id in State.idx.byChunk[ck] or {} do
		planetParts[id] = nil
	end
	chunks[ck] = nil
	-- Forget other players' fleets that were only known from this chunk.
	for id, f in State.fleets do
		if f.owner ~= State.userId and Grid.chunkKey(Grid.chunkOf(f.x, f.y)) == ck then
			State.fleets[id] = nil
		end
	end
end

-- Where a fleet is drawn now: between tiles while it moves.
local function fleetPosition(f: any, now: number): Vector3
	local m = f.move
	if not m then
		return Iso.centre(f.x, f.y)
	end
	local t = (now - m.startedAt) / World.SECONDS_PER_TILE
	local n = math.clamp(math.floor(t), 0, #m.path)
	local a = if n == 0 then m.from else m.path[n]
	if n >= #m.path then
		return Iso.centre(a[1], a[2])
	end
	local b = m.path[n + 1]
	local frac = t - math.floor(t)
	return Iso.centre(a[1], a[2]):Lerp(Iso.centre(b[1], b[2]), frac)
end

function WorldView.fleetTile(f: any): (number, number)
	if f.move then
		local s = Path.tileAt(f.move, State.now())
		return s[1], s[2]
	end
	return f.x, f.y
end

local function fleetColor(f: any): Color3
	if f.kind ~= "player" then
		return Ui.COLORS.warn
	elseif f.owner == State.userId then
		return Ui.COLORS.good
	end
	return Ui.COLORS.bad
end

local function syncFleetPart(f: any)
	local p = fleetParts[f.id]
	if not p then
		local body = part({
			Size = Vector3.new(T * 0.7, T * 0.35, T * 0.7),
			Material = Enum.Material.Neon,
		}, folders.Fleets)
		local label = Ui.make("BillboardGui", {
			Size = UDim2.fromOffset(120, 24),
			StudsOffsetWorldSpace = Vector3.new(0, T * 0.9, 0),
			AlwaysOnTop = true,
			MaxDistance = 260,
			Adornee = body,
			Parent = body,
		}, {
			Ui.label(if f.tag then `[{f.tag}] {f.name}` else f.name, {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				MaxText = 14,
				TextStrokeTransparency = 0.4,
			}),
		})
		p = { body = body, label = label }
		fleetParts[f.id] = p
	end
	p.body.Color = fleetColor(f)
	local text = (p.label :: any):FindFirstChildOfClass("TextLabel")
	if text then
		text.Text = if f.tag then `[{f.tag}] {f.name}` else f.name
	end
end

local function dropFleetPart(id: string)
	local p = fleetParts[id]
	if p then
		p.body:Destroy()
		fleetParts[id] = nil
	end
end

local function clearMarks()
	for _, m in marks do
		m:Destroy()
	end
	table.clear(marks)
end

local function markTile(x: number, y: number, color: Color3, height: number?)
	local m = part({
		Size = Vector3.new(T * 0.9, height or 0.2, T * 0.9),
		Position = Iso.centre(x, y) + Vector3.new(0, 0.05, 0),
		Color = color,
		Material = Enum.Material.Neon,
		Transparency = 0.35,
	}, folders.Marks)
	table.insert(marks, m)
end

-- Highlights for the selection: a planet's gold contact tiles, a fleet's tile and its path.
local function drawMarks()
	clearMarks()
	local sel = State.selected
	if not sel then
		return
	end
	if sel.kind == "planet" then
		for _, t in GalaxyRules.contactTiles(State.map.planets[sel.id]) do
			markTile(t[1], t[2], Ui.COLORS.gold)
		end
	elseif sel.kind == "fleet" then
		local f = State.fleets[sel.id]
		if f and f.move then
			local done = Path.stepsDone(f.move, State.now())
			for i = done + 1, #f.move.path do
				local s = f.move.path[i]
				local dot = part({
					Shape = Enum.PartType.Ball,
					Size = Vector3.new(0.8, 0.8, 0.8),
					Position = Iso.centre(s[1], s[2]) + Vector3.new(0, 0.4, 0),
					Color = Ui.COLORS.accent,
					Material = Enum.Material.Neon,
				}, folders.Marks)
				table.insert(marks, dot)
			end
		end
	else
		markTile(sel.x, sel.y, Ui.COLORS.accent)
	end
end

local function fleetAtTile(x: number, y: number): any
	for _, f in State.fleets do
		local fx, fy = WorldView.fleetTile(f)
		if fx == x and fy == y then
			return f
		end
	end
	return nil
end

local function onTap(x: number, y: number)
	if not State.ready or CameraRig.isFar() then
		return
	end
	local sel = State.selected
	if (State.mode == "move" or State.mode == "fold") and sel and sel.kind == "fleet" then
		local action = State.mode
		State.setMode("idle")
		task.spawn(function()
			local ok, result = Net.request(action, sel.id, x, y)
			if ok then
				State.fleets[result.id] = result
				State.changed:fire("fleet", result.id)
			else
				State.say(result)
			end
		end)
		return
	end
	local f = fleetAtTile(x, y)
	if f then
		State.select({ kind = "fleet", id = f.id, x = x, y = y })
		return
	end
	local k = Grid.key(x, y)
	local planetId = State.idx.blockAt[k]
	if planetId then
		State.select({ kind = "planet", id = planetId, x = x, y = y })
		return
	end
	local moonId = State.idx.moonAt[k]
	if moonId then
		State.select({ kind = "moon", id = moonId, x = x, y = y })
		return
	end
	State.select({ kind = "tile", id = k, x = x, y = y })
end

local function wantedChunks(): { number }
	if CameraRig.isFar() then
		return {}
	end
	local fx, fy = CameraRig.focusTile()
	local cx, cy = Grid.chunkOf(math.clamp(fx, 1, Grid.SIZE), math.clamp(fy, 1, Grid.SIZE))
	local reach = math.clamp(math.ceil(CameraRig.distance * 1.3 / (CHUNK * T)), 1, 3)
	local out = {}
	for dy = -reach, reach do
		for dx = -reach, reach do
			local x, y = cx + dx, cy + dy
			if x >= 0 and y >= 0 and x < Grid.CHUNKS and y < Grid.CHUNKS then
				table.insert(out, Grid.chunkKey(x, y))
			end
		end
	end
	return out
end

local lastWanted = ""

local function refreshChunks()
	local wanted = wantedChunks()
	table.sort(wanted)
	local sig = table.concat(wanted, ",")
	if sig == lastWanted then
		return
	end
	lastWanted = sig
	local set: { [number]: boolean } = {}
	for _, ck in wanted do
		set[ck] = true
		if not chunks[ck] then
			buildChunk(ck)
		end
	end
	for ck in chunks do
		if not set[ck] then
			dropChunk(ck)
		end
	end
	local ok, result = Net.request("watch", wanted)
	if ok then
		for _, c in result do
			for _, pv in c.planets do
				State.planets[pv.id] = pv
				refreshPlanet(pv.id)
			end
			for _, m in c.moons do
				State.moons[m.id] = m.hp
			end
			for _, fv in c.fleets do
				State.fleets[fv.id] = fv
			end
		end
		State.changed:fire("fleets")
	end
end

local function buildBlackHole()
	local mid = Iso.centre(Grid.CENTRE + 0.5, Grid.CENTRE + 0.5)
	local r = Layers.BLACK_HOLE_TILES * T
	part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.5, r * 2, r * 2),
		CFrame = CFrame.new(mid) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.new(0, 0, 0),
	}, root)
	part({
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.3, r * 2.15, r * 2.15),
		CFrame = CFrame.new(mid - Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 140, 60),
		Material = Enum.Material.Neon,
	}, root)
end

local function setupLighting()
	Lighting.Ambient = Color3.fromRGB(120, 120, 150)
	Lighting.OutdoorAmbient = Color3.fromRGB(120, 120, 150)
	Lighting.Brightness = 1
	Lighting.ClockTime = 0
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 100000
end

function WorldView.init()
	root = Ui.make("Folder", { Name = "SeedWarMap", Parent = workspace })
	for _, name in { "Ground", "Planets", "Moons", "Fleets", "Marks" } do
		folders[name] = Ui.make("Folder", { Name = name, Parent = root })
	end
	CameraRig.tapped:connect(onTap)
	State.changed:connect(function(what, id)
		if what == "planet" then
			refreshPlanet(id)
		elseif what == "selection" or what == "fleet" or what == "fleets" then
			drawMarks()
		end
	end)
	CameraRig.farChanged:connect(function(far)
		root.Parent = if far then nil else workspace
	end)
end

function WorldView.start()
	setupLighting()
	while not State.ready do
		State.changed:wait()
	end
	buildBlackHole()
	task.spawn(function()
		while true do
			refreshChunks()
			task.wait(0.4)
		end
	end)
	local markTimer = 0
	RunService.RenderStepped:Connect(function(dt)
		local now = State.now()
		for id, f in State.fleets do
			local ck = Grid.chunkKey(Grid.chunkOf(WorldView.fleetTile(f)))
			if chunks[ck] or f.owner == State.userId then
				syncFleetPart(f)
				fleetParts[id].body.Position = fleetPosition(f, now) + Vector3.new(0, T * 0.2, 0)
			else
				dropFleetPart(id)
			end
		end
		for id in fleetParts do
			if not State.fleets[id] then
				dropFleetPart(id)
			end
		end
		-- Redraw the selected fleet's remaining path now and then as it moves.
		markTimer += dt
		if markTimer > 1 then
			markTimer = 0
			local sel = State.selected
			if sel and sel.kind == "fleet" then
				drawMarks()
			end
		end
	end)
end

return WorldView
