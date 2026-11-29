--!strict
-- The isometric camera and touch controls: drag to pan, pinch to zoom, tap to pick a tile.
-- A mouse works too (drag, wheel, click) so the game can be tested on a computer.
-- Zoomed far out, the map turns into the heat map (see HeatMap).

local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

local Lib = script.Parent.Parent.Lib
local Iso = require(Lib.Iso)
local State = require(Lib.State)

local CameraRig = {}

CameraRig.MIN_DISTANCE = 30
CameraRig.MAX_DISTANCE = 700
CameraRig.FAR_DISTANCE = 420 -- past this the heat map takes over

CameraRig.focus = Iso.centre(290, 290)
CameraRig.distance = 140

CameraRig.tapped = Signal.new() -- (tileX, tileY)
CameraRig.farChanged = Signal.new() -- (isFar)

-- Looking down from the south-east at about 50 degrees, like an isometric game.
local VIEW_DIR = Vector3.new(-1, -1.55, -1).Unit
local FLAT_FWD = Vector3.new(VIEW_DIR.X, 0, VIEW_DIR.Z).Unit
local FLAT_RIGHT = Vector3.new(-FLAT_FWD.Z, 0, FLAT_FWD.X)

local wasFar = false

function CameraRig.isFar(): boolean
	return CameraRig.distance >= CameraRig.FAR_DISTANCE
end

function CameraRig.lookAtTile(x: number, y: number, distance: number?)
	CameraRig.focus = Iso.centre(x, y)
	if distance then
		CameraRig.distance = math.clamp(distance, CameraRig.MIN_DISTANCE, CameraRig.MAX_DISTANCE)
	end
end

function CameraRig.focusTile(): (number, number)
	return Iso.tileAt(CameraRig.focus)
end

local function clampFocus()
	local maxStud = 580 * Iso.TILE
	CameraRig.focus =
		Vector3.new(math.clamp(CameraRig.focus.X, 0, maxStud), 0, math.clamp(CameraRig.focus.Z, 0, maxStud))
end

-- How many studs one screen pixel covers at the focus.
local function studsPerPixel(): number
	local cam = workspace.CurrentCamera
	local h = math.max(1, cam.ViewportSize.Y)
	return 2 * CameraRig.distance * math.tan(math.rad(cam.FieldOfView / 2)) / h
end

local function pan(delta: Vector2)
	local k = studsPerPixel()
	CameraRig.focus -= (FLAT_RIGHT * delta.X - FLAT_FWD * delta.Y) * k
	clampFocus()
end

local function zoomBy(factor: number)
	CameraRig.distance =
		math.clamp(CameraRig.distance * factor, CameraRig.MIN_DISTANCE, CameraRig.MAX_DISTANCE)
end

local function tapAt(screen: Vector2)
	local cam = workspace.CurrentCamera
	local ray = cam:ViewportPointToRay(screen.X, screen.Y)
	local hit = Iso.hitPlane(ray.Origin, ray.Direction)
	if hit then
		local x, y = Iso.tileAt(hit)
		CameraRig.tapped:fire(x, y)
	end
end

type Touch = { start: Vector2, last: Vector2, at: number, moved: number }

local touches: { [InputObject]: Touch } = {}
local mouse: Touch? = nil

local function touchCount(): number
	local n = 0
	for _ in touches do
		n += 1
	end
	return n
end

local function twoTouches(): (Touch?, Touch?)
	local a, b
	for _, t in touches do
		if not a then
			a = t
		elseif not b then
			b = t
		end
	end
	return a, b
end

local function onBegan(input: InputObject, processed: boolean)
	if processed then
		return
	end
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	if input.UserInputType == Enum.UserInputType.Touch then
		touches[input] = { start = pos, last = pos, at = os.clock(), moved = 0 }
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		mouse = { start = pos, last = pos, at = os.clock(), moved = 0 }
	end
end

local function onChanged(input: InputObject, _processed: boolean)
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	if input.UserInputType == Enum.UserInputType.Touch then
		local t = touches[input]
		if not t then
			return
		end
		if touchCount() >= 2 then
			local a, b = twoTouches()
			if a and b then
				local other = if a == t then b else a
				local before = (t.last - other.last).Magnitude
				local after = (pos - other.last).Magnitude
				if before > 1 and after > 1 then
					zoomBy(before / after)
				end
				-- Pan by half the movement, since the midpoint moves half as far.
				pan((pos - t.last) / 2)
			end
		else
			pan(pos - t.last)
		end
		t.moved += (pos - t.last).Magnitude
		t.last = pos
	elseif input.UserInputType == Enum.UserInputType.MouseMovement then
		local m = mouse
		if m then
			pan(pos - m.last)
			m.moved += (pos - m.last).Magnitude
			m.last = pos
		end
	elseif input.UserInputType == Enum.UserInputType.MouseWheel then
		zoomBy(if input.Position.Z > 0 then 0.85 else 1 / 0.85)
	end
end

local TAP_MOVE = 14 -- pixels
local TAP_TIME = 0.45 -- seconds

local function onEnded(input: InputObject, _processed: boolean)
	if input.UserInputType == Enum.UserInputType.Touch then
		local t = touches[input]
		local single = touchCount() == 1
		touches[input] = nil
		if t and single and t.moved < TAP_MOVE and os.clock() - t.at < TAP_TIME then
			tapAt(t.last)
		end
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		local m = mouse
		mouse = nil
		if m and m.moved < TAP_MOVE and os.clock() - m.at < TAP_TIME then
			tapAt(m.last)
		end
	end
end

function CameraRig.init()
	UserInputService.InputBegan:Connect(onBegan)
	UserInputService.InputChanged:Connect(onChanged)
	UserInputService.InputEnded:Connect(onEnded)
	State.changed:connect(function(what)
		if what == "ready" then
			local home = State.home
			local mine = State.myFleets()[1]
			if mine then
				CameraRig.lookAtTile(mine.x, mine.y, 120)
			elseif home then
				CameraRig.lookAtTile(home.x, home.y, 120)
			end
		end
	end)
end

function CameraRig.start()
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 40
	RunService:BindToRenderStep("SeedWarCamera", Enum.RenderPriority.Camera.Value, function()
		cam.CameraType = Enum.CameraType.Scriptable
		local eye = CameraRig.focus - VIEW_DIR * CameraRig.distance
		cam.CFrame = CFrame.lookAt(eye, CameraRig.focus)
		local far = CameraRig.isFar()
		if far ~= wasFar then
			wasFar = far
			CameraRig.farChanged:fire(far)
		end
	end)
end

return CameraRig
