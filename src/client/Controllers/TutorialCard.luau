--!strict
-- The tutorial card in the corner: the current step's title and text, Next for reading
-- steps and Skip. It also reports the steps only the phone can see (looking at the heat
-- map, tapping a planet, opening the fleet screen or the inbox).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local TutorialDefs = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Tutorial"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local CameraRig = require(script.Parent.CameraRig)

local TutorialCard = {}

local card: Frame
local title: TextLabel
local body: TextLabel
local nextButton: TextButton
local collapsed = false

local function current(): any
	local p = State.profile
	if not p then
		return nil
	end
	return TutorialDefs.STEPS[p.tutorial + 1]
end

function TutorialCard.report(trigger: string)
	local step = current()
	if step and step.trigger == trigger then
		task.spawn(Net.request, "tutorial", trigger)
	end
end

local function refresh()
	local step = current()
	card.Visible = step ~= nil
	if not step then
		return
	end
	local p = State.profile
	title.Text = `{step.title} ({p.tutorial + 1}/{#TutorialDefs.STEPS})`
	body.Text = step.text
	body.Visible = not collapsed
	nextButton.Visible = step.trigger == "ack" and not collapsed
	card.Size = if collapsed then UDim2.new(0.5, 0, 0, 40) else UDim2.new(0.5, 0, 0, 170)
end

function TutorialCard.init()
	local gui = Ui.make("ScreenGui", {
		Name = "SeedWarTutorial",
		ResetOnSpawn = false,
		DisplayOrder = 7,
		ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	card = Ui.make("Frame", {
		Position = UDim2.fromOffset(8, 118),
		Size = UDim2.new(0.5, 0, 0, 170),
		BackgroundColor3 = Ui.COLORS.panel,
		BackgroundTransparency = 0.05,
		Visible = false,
		Parent = gui,
	}, { Ui.corner(10), Ui.pad(8), Ui.make("UISizeConstraint", { MaxSize = Vector2.new(360, 200) }) })
	title = Ui.label("", {
		Size = UDim2.new(1, -40, 0, 24),
		Font = Enum.Font.GothamBold,
		TextColor3 = Ui.COLORS.gold,
		MaxText = 16,
		Parent = card,
	})
	Ui.button("_", function()
		collapsed = not collapsed
		refresh()
	end, { Size = UDim2.fromOffset(34, 24), Position = UDim2.new(1, -34, 0, 0), Parent = card })
	body = Ui.label("", {
		Size = UDim2.new(1, 0, 1, -70),
		Position = UDim2.fromOffset(0, 26),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = Ui.COLORS.text,
		MaxText = 14,
		Parent = card,
	})
	nextButton = Ui.button("Next", function()
		TutorialCard.report("ack")
	end, { Size = UDim2.new(0, 90, 0, 36), Position = UDim2.new(1, -90, 1, -36), Parent = card })
	Ui.button("Skip tutorial", function()
		task.spawn(Net.request, "skipTutorial")
	end, {
		Size = UDim2.new(0, 120, 0, 36),
		Position = UDim2.new(0, 0, 1, -36),
		BackgroundColor3 = Ui.COLORS.panel,
		Parent = card,
	})
	State.changed:connect(function(what)
		if what == "profile" or what == "ready" then
			refresh()
		elseif what == "selection" then
			local sel = State.selected
			if sel and sel.kind == "planet" then
				TutorialCard.report("tappedPlanet")
			end
		end
	end)
	CameraRig.farChanged:connect(function(far)
		if far then
			TutorialCard.report("sawHeatMap")
		end
	end)
end

return TutorialCard
