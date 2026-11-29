--!strict
-- Placeholder controller for milestone 1: shows the build on screen so a phone test
-- confirms the client starts. Replaced by the real HUD in milestone 2.

local Players = game:GetService("Players")

local Hud = {}

function Hud.start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SeedWarHud"
	gui.ResetOnSpawn = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 0.08)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = "Seed War: milestone 1"
	label.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

return Hud
