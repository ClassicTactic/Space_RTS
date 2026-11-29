--!strict
-- The far-zoom view: the whole galaxy as a grid of chunks, coloured by how many planets are
-- held and how many fleets are there. Tap a square to zoom in on it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Grid = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Grid"))
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local CameraRig = require(script.Parent.CameraRig)

local HeatMap = {}

local gui: ScreenGui
local cells: { [number]: Frame } = {}

local function colourFor(planets: number, fleets: number, mine: number, layer: number): Color3
	if mine > 0 then
		return Ui.COLORS.good:Lerp(Color3.new(1, 1, 1), math.min(0.4, mine / 10))
	end
	local heat = math.min(1, (planets + fleets * 0.5) / 12)
	local base = Color3.fromRGB(16 + layer * 6, 18, 34 + layer * 4)
	if layer == 0 then
		base = Color3.new(0, 0, 0)
	end
	return base:Lerp(Color3.fromRGB(255, 120, 40), heat)
end

local function refresh()
	local ok, heat = Net.request("heat")
	if not ok then
		return
	end
	for ck, cell in cells do
		local k = tostring(ck)
		local cx, cy = ck % 256, ck // 256
		local layer = Grid.layerAt(cx * World.CHUNK_TILES + 10, cy * World.CHUNK_TILES + 10)
		cell.BackgroundColor3 = colourFor(heat.planets[k] or 0, heat.fleets[k] or 0, heat.mine[k] or 0, layer)
	end
end

local function build()
	gui = Ui.make("ScreenGui", {
		Name = "SeedWarHeatMap",
		ResetOnSpawn = false,
		Enabled = false,
		IgnoreGuiInset = true,
		DisplayOrder = 1,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	Ui.make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Ui.COLORS.bg, Parent = gui })
	local board = Ui.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.92),
		BackgroundTransparency = 1,
		Rotation = 45, -- diamond, to match the isometric map
		Parent = gui,
	}, { Ui.make("UIAspectRatioConstraint", { AspectRatio = 1 }) })
	local n = Grid.CHUNKS
	for cy = 0, n - 1 do
		for cx = 0, n - 1 do
			local ck = Grid.chunkKey(cx, cy)
			local cell = Ui.make("TextButton", {
				Text = "",
				AutoButtonColor = false,
				BorderSizePixel = 0,
				Size = UDim2.fromScale(1 / n * 0.94, 1 / n * 0.94),
				Position = UDim2.fromScale(cx / n, cy / n),
				BackgroundColor3 = Ui.COLORS.panel,
				Parent = board,
			})
			cell.Activated:Connect(function()
				local mid = World.CHUNK_TILES // 2
				CameraRig.lookAtTile(cx * World.CHUNK_TILES + mid, cy * World.CHUNK_TILES + mid, 160)
			end)
			cells[ck] = cell
		end
	end
	Ui.label("Galaxy heat map. Tap a square to zoom in.", {
		Size = UDim2.new(1, -24, 0, 30),
		Position = UDim2.fromOffset(12, 12),
		TextXAlignment = Enum.TextXAlignment.Center,
		Parent = gui,
	})
end

function HeatMap.start()
	build()
	CameraRig.farChanged:connect(function(far)
		gui.Enabled = far
		if far then
			task.spawn(refresh)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(10)
			if gui.Enabled then
				refresh()
			end
		end
	end)
end

return HeatMap
