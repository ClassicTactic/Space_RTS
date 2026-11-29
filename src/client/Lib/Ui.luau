--!strict
-- Small helpers for building phone-friendly UI in code: sizes in screen scale, big tap targets,
-- text that scales but never gets tiny or huge.

local Ui = {}

Ui.COLORS = {
	bg = Color3.fromRGB(14, 18, 32),
	panel = Color3.fromRGB(24, 30, 50),
	panelLight = Color3.fromRGB(38, 46, 72),
	accent = Color3.fromRGB(90, 200, 255),
	good = Color3.fromRGB(90, 220, 120),
	bad = Color3.fromRGB(240, 90, 90),
	warn = Color3.fromRGB(250, 190, 70),
	text = Color3.fromRGB(235, 240, 255),
	dim = Color3.fromRGB(150, 160, 190),
	gold = Color3.fromRGB(240, 200, 80),
}

Ui.RESOURCE_COLORS = {
	Color3.fromRGB(190, 110, 255), -- Fluxium
	Color3.fromRGB(150, 165, 190), -- Structium
	Color3.fromRGB(90, 210, 230), -- Silicon
	Color3.fromRGB(200, 140, 70), -- Carbon
}

-- Creates an instance, sets its properties and parents its children.
function Ui.make(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className :: any)
	local parent = nil
	for k, v in props or {} do
		if k == "Parent" then
			parent = v
		else
			(inst :: any)[k] = v
		end
	end
	for _, c in children or {} do
		c.Parent = inst
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function Ui.corner(radius: number?): UICorner
	return Ui.make("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Ui.pad(px: number): UIPadding
	return Ui.make("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	})
end

function Ui.textLimit(maxSize: number, minSize: number?): UITextSizeConstraint
	return Ui.make("UITextSizeConstraint", { MaxTextSize = maxSize, MinTextSize = minSize or 10 })
end

function Ui.label(text: string, props: { [string]: any }?): TextLabel
	local p = {
		Text = text,
		BackgroundTransparency = 1,
		TextColor3 = Ui.COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.fromScale(1, 0.2),
	}
	local maxText = 20
	for k, v in props or {} do
		if k == "MaxText" then
			maxText = v
		else
			p[k] = v
		end
	end
	return Ui.make("TextLabel", p, { Ui.textLimit(maxText) })
end

function Ui.button(text: string, onClick: () -> (), props: { [string]: any }?): TextButton
	local p = {
		Text = text,
		BackgroundColor3 = Ui.COLORS.panelLight,
		TextColor3 = Ui.COLORS.text,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		AutoButtonColor = true,
		Size = UDim2.fromScale(0.3, 1),
	}
	for k, v in props or {} do
		p[k] = v
	end
	local b = Ui.make("TextButton", p, { Ui.corner(8), Ui.textLimit(18), Ui.pad(4) })
	b.Activated:Connect(onClick)
	return b
end

function Ui.list(direction: Enum.FillDirection, gap: number?): UIListLayout
	return Ui.make("UIListLayout", {
		FillDirection = direction,
		Padding = UDim.new(0, gap or 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
end

-- Big numbers as 1.2k / 3.4M.
function Ui.short(n: number): string
	local a = math.abs(n)
	if a >= 1e6 then
		return string.format("%.1fM", n / 1e6)
	elseif a >= 1e4 then
		return string.format("%.1fk", n / 1e3)
	end
	return tostring(math.floor(n + 0.5))
end

-- Seconds as "2h 5m", "4m 10s" or "9s".
function Ui.duration(s: number): string
	s = math.max(0, math.floor(s))
	local d, h, m = s // 86400, (s % 86400) // 3600, (s % 3600) // 60
	if d > 0 then
		return `{d}d {h}h`
	elseif h > 0 then
		return `{h}h {m}m`
	elseif m > 0 then
		return `{m}m {s % 60}s`
	end
	return `{s}s`
end

return Ui
