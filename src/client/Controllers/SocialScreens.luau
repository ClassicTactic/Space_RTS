--!strict
-- The phone's social screens: player profiles, writing transmissions, friends and blocked
-- players, and the guild menu (chat, members, officer tools, marked planets, creating and
-- joining guilds). Map buttons: View profile and Message on other players' fleets, Send
-- resources on a guild mate's fleet next to yours, Rename on your own fleets, and Mark for
-- guild officers on planets. The server checks every rule again.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Grid = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Grid"))
local SocialRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Social"))
local Config = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Social"))
local Resources = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Resources"))
local Ships = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Ships"))

local Lib = script.Parent.Parent.Lib
local Net = require(Lib.Net)
local State = require(Lib.State)
local Ui = require(Lib.Ui)
local Hud = require(script.Parent.Hud)
local Panels = require(script.Parent.Panels)
local CameraRig = require(script.Parent.CameraRig)
local WorldView = require(script.Parent.WorldView)

local SocialScreens = {}

local body: ScrollingFrame? = nil
local profileView: any = nil
local friendsView: any = nil
local guildView: any = nil
local guildList: { any } = {}
local form: { title: string, fields: { any }, label: string, submit: (values: { string }) -> () }? = nil

-- Small building blocks for a sheet body.

local function line(s: string, color: Color3?, height: number?)
	Ui.label(s, {
		Size = UDim2.new(1, 0, 0, height or 24),
		TextColor3 = color or Ui.COLORS.text,
		TextWrapped = true,
		MaxText = 15,
		Parent = body,
	})
end

local function row(): Frame
	return Ui.make("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Parent = body,
	}, { Ui.list(Enum.FillDirection.Horizontal, 6) })
end

local function btn(parent: Instance, text: string, fn: () -> (), width: number?, color: Color3?)
	Ui.button(text, fn, {
		Size = UDim2.new(0, width or 110, 1, 0),
		BackgroundColor3 = color or Ui.COLORS.panelLight,
		Parent = parent,
	})
end

local function request(action: string, ...: any): (boolean, any)
	local ok, result = Net.request(action, ...)
	if not ok then
		State.say(result)
	end
	return ok, result
end

local function textBox(placeholder: string, height: number, multiline: boolean, default: string?): TextBox
	return Ui.make("TextBox", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = Ui.COLORS.panelLight,
		TextColor3 = Ui.COLORS.text,
		PlaceholderText = placeholder,
		PlaceholderColor3 = Ui.COLORS.dim,
		Text = default or "",
		ClearTextOnFocus = false,
		MultiLine = multiline,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = if multiline then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		Parent = body,
	}, { Ui.corner(8), Ui.pad(6) })
end

-- A form sheet: a few text boxes and a button. Used for transmissions, names, transfers.
local function openForm(title: string, fields: { any }, label: string, submit: (values: { string }) -> ())
	form = { title = title, fields = fields, label = label, submit = submit }
	Panels.open("form", title)
end

local function formSheet(b: ScrollingFrame)
	body = b
	local f = form
	if not f then
		return
	end
	local boxes: { TextBox } = {}
	for _, field in f.fields do
		line(field.label, Ui.COLORS.dim)
		table.insert(
			boxes,
			textBox(
				field.hint or "",
				if field.multiline then 140 else 40,
				field.multiline == true,
				field.default
			)
		)
	end
	local r = row()
	btn(r, f.label, function()
		local values = {}
		for i, box in boxes do
			values[i] = box.Text
		end
		task.spawn(f.submit, values)
	end, 140, Ui.COLORS.accent:Lerp(Ui.COLORS.panelLight, 0.5))
end

local function compose(userId: number, name: string, subject: string?)
	openForm(
		`Transmission to {name}`,
		{
			{ label = "Subject", hint = "Attack report, trade, truce...", default = subject },
			{ label = "Message", hint = "Write your message", multiline = true },
		},
		"Send",
		function(values)
			if request("transmit", userId, values[1], values[2]) then
				State.say(`Sent to {name}`)
				Panels.open("inbox", "Inbox")
			end
		end
	)
end

-- Profiles.

local function showProfile(userId: number, fleetId: string?)
	task.spawn(function()
		local ok, view = request("viewProfile", userId, fleetId)
		if ok then
			profileView = view
			Panels.open("profile", view.name or "Player")
		end
	end)
end

local function profileSheet(b: ScrollingFrame)
	body = b
	local v = profileView
	if not v then
		return
	end
	if v.guildTag then
		line(`[{v.guildTag}] {v.guildName or ""}`, Ui.COLORS.gold)
	else
		line("No guild", Ui.COLORS.dim)
	end
	line(`Seed ship level {v.seedLevel or 1} · {v.planets or 0} planets held`)
	if v.power then
		line(`Power: {Ui.short(v.power)} damage per second`)
	end
	local stats = v.stats or {}
	line(
		`Wins {stats.wins or 0} · Losses {stats.losses or 0} · Captures {stats.captures or 0}`,
		Ui.COLORS.dim
	)
	if v.accolades and #v.accolades > 0 then
		line(`Accolades: {table.concat(v.accolades, ", ")}`, Ui.COLORS.gold, 40)
	end
	if v.fleet then
		local parts = {}
		for kind, n in v.fleet.ships do
			local def = Ships.DEFS[kind]
			table.insert(parts, `{n} {if def then def.name else kind}`)
		end
		line(`Fleet {v.fleet.name}: {table.concat(parts, ", ")}`, Ui.COLORS.dim, 40)
	end
	if v.userId == State.userId then
		return
	end
	local r = row()
	btn(r, "Message", function()
		compose(v.userId, v.name)
	end)
	btn(r, if v.isFriend then "Unfriend" else "Add friend", function()
		task.spawn(function()
			if request("setFriend", v.userId, not v.isFriend) then
				showProfile(v.userId)
			end
		end)
	end)
	btn(r, if v.isBlocked then "Unblock" else "Block", function()
		task.spawn(function()
			if request("setBlocked", v.userId, not v.isBlocked) then
				showProfile(v.userId)
			end
		end)
	end, nil, Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.6))
	local g = guildView
	if g and not g.none and SocialRules.can(g.myRank, "invite") and v.guild ~= g.id then
		local r2 = row()
		btn(r2, `Invite to [{g.tag}]`, function()
			task.spawn(function()
				if request("guildInvite", v.userId) then
					State.say("Invite sent")
				end
			end)
		end, 180)
	end
end

-- Friends and blocked players.

local function showFriends()
	task.spawn(function()
		local ok, view = request("friends")
		if ok then
			friendsView = view
			Panels.open("friends", "Friends")
		end
	end)
end

local function friendsSheet(b: ScrollingFrame)
	body = b
	local v = friendsView
	if not v then
		return
	end
	if #v.friends == 0 then
		line("No friends yet. Add them from a player's profile (tap their fleet).", Ui.COLORS.dim, 40)
	end
	for _, f in v.friends do
		local r = row()
		Ui.label(`{if f.online then "● " else "○ "}{f.name}`, {
			Size = UDim2.new(0, 170, 1, 0),
			TextColor3 = if f.online then Ui.COLORS.good else Ui.COLORS.dim,
			MaxText = 15,
			Parent = r,
		})
		btn(r, "Profile", function()
			showProfile(f.userId)
		end, 90)
		btn(r, "Message", function()
			compose(f.userId, f.name)
		end, 90)
	end
	if #v.blocked > 0 then
		line("Blocked (their transmissions never reach you)", Ui.COLORS.dim)
		for _, f in v.blocked do
			local r = row()
			Ui.label(f.name, { Size = UDim2.new(0, 170, 1, 0), MaxText = 15, Parent = r })
			btn(r, "Unblock", function()
				task.spawn(function()
					if request("setBlocked", f.userId, false) then
						showFriends()
					end
				end)
			end, 90)
		end
	end
end

-- Guild.

local function loadGuild(): boolean
	local ok, view = request("guildInfo")
	if not ok then
		return false
	end
	guildView = view
	if view.none then
		local okList, list = request("guildList")
		guildList = if okList then list else {}
	end
	return true
end

local function showGuild()
	task.spawn(function()
		if loadGuild() then
			Panels.open("guild", if guildView.none then "Guilds" else `[{guildView.tag}] {guildView.name}`)
		end
	end)
end

local function reopenGuild()
	if Panels.current() == "guild" then
		showGuild()
	end
end

local function chatLine(m: any)
	local blocked = State.profile and State.profile.blocked and State.profile.blocked[tostring(m.fromId)]
	if blocked then
		return
	end
	line(`{m.from}: {m.text}`, if m.fromId == State.userId then Ui.COLORS.accent else Ui.COLORS.text, 40)
	if m.coords and #m.coords > 0 then
		local r = row()
		for _, c in m.coords do
			btn(r, `{c[1]}, {c[2]}`, function()
				Panels.close()
				CameraRig.lookAtTile(c[1], c[2], 120)
			end, 100)
		end
	end
end

local function createGuildForm()
	openForm(
		"Create a guild",
		{
			{ label = `Guild name (up to {Config.NAME_MAX} characters)`, hint = "Name" },
			{ label = "Tag (3 letters or digits)", hint = "ABC" },
		},
		"Create",
		function(values)
			if request("guildCreate", values[1], values[2]) then
				showGuild()
			end
		end
	)
end

local function guildSheet(b: ScrollingFrame)
	body = b
	local g = guildView
	if not g then
		return
	end
	if g.none then
		line("You're not in a guild. Join one or start your own.", Ui.COLORS.dim)
		local r = row()
		btn(r, "Create a guild", createGuildForm, 160, Ui.COLORS.accent:Lerp(Ui.COLORS.panelLight, 0.5))
		for _, entry in guildList do
			local gr = row()
			Ui.label(
				`[{entry.tag}] {entry.name} · {entry.members}/{Config.GUILD_MAX} · power {Ui.short(
					entry.power
				)}`,
				{
					Size = UDim2.new(0, 240, 1, 0),
					MaxText = 14,
					Parent = gr,
				}
			)
			btn(gr, if entry.open then "Join" else "Invite only", function()
				task.spawn(function()
					if request("guildJoin", entry.id) then
						showGuild()
					end
				end)
			end, 100)
		end
		return
	end

	line(
		`{#g.members}/{Config.GUILD_MAX} members · guild power {Ui.short(g.power)} · you are {g.myRank}`,
		Ui.COLORS.gold
	)

	-- Chat: the last messages, then a box to write.
	line("Guild chat", Ui.COLORS.dim)
	local from = math.max(1, #g.chat - 19)
	for i = from, #g.chat do
		chatLine(g.chat[i])
	end
	local box = textBox("Say something to your guild (coordinates like 120, 45 become links)", 40, false)
	local cr = row()
	btn(cr, "Send", function()
		local text = box.Text
		task.spawn(function()
			if request("guildChat", text) then
				showGuild()
			end
		end)
	end, 100, Ui.COLORS.accent:Lerp(Ui.COLORS.panelLight, 0.5))

	-- Marked planets.
	for _, pair in { { "Home planets", g.homes }, { "Target planets", g.targets } } do
		local list: { any } = pair[2]
		if #list > 0 then
			line(pair[1], Ui.COLORS.dim)
			for _, m in list do
				local r = row()
				Ui.label(`Planet {m.id} at {m.x}, {m.y}{if m.ownerName then ` · {m.ownerName}` else ""}`, {
					Size = UDim2.new(0, 220, 1, 0),
					MaxText = 14,
					Parent = r,
				})
				btn(r, "Go", function()
					Panels.close()
					CameraRig.lookAtTile(m.x, m.y, 140)
				end, 60)
			end
		end
	end

	-- Members.
	line("Members", Ui.COLORS.dim)
	for _, m in g.members do
		local r = row()
		Ui.label(`{if m.online then "● " else "○ "}{m.name} · {m.rank} · {Ui.short(m.power)}`, {
			Size = UDim2.new(0, 210, 1, 0),
			TextColor3 = if m.online then Ui.COLORS.text else Ui.COLORS.dim,
			MaxText = 14,
			Parent = r,
		})
		if m.userId ~= State.userId then
			btn(r, "Profile", function()
				showProfile(m.userId)
			end, 70)
			if SocialRules.can(g.myRank, "rank") then
				if m.rank == "member" then
					btn(r, "Promote", function()
						task.spawn(function()
							if request("guildRank", m.userId, "officer") then
								showGuild()
							end
						end)
					end, 80)
				elseif m.rank == "officer" then
					btn(r, "Demote", function()
						task.spawn(function()
							if request("guildRank", m.userId, "member") then
								showGuild()
							end
						end)
					end, 80)
					btn(r, "Make leader", function()
						Panels.confirm(`Hand leadership to {m.name}?`, function()
							task.spawn(function()
								if request("guildRank", m.userId, "leader") then
									showGuild()
								end
							end)
						end)
					end, 100)
				end
			end
			if
				SocialRules.can(g.myRank, "kick")
				and SocialRules.rankValue(m.rank) < SocialRules.rankValue(g.myRank)
			then
				btn(r, "Remove", function()
					Panels.confirm(`Remove {m.name} from the guild?`, function()
						task.spawn(function()
							if request("guildKick", m.userId) then
								showGuild()
							end
						end)
					end)
				end, 80, Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.6))
			end
		end
	end

	-- Officer and leader tools.
	local tools = row()
	if SocialRules.can(g.myRank, "broadcast") then
		btn(tools, "Transmit to all", function()
			openForm(
				"Transmit to every member",
				{
					{ label = "Subject", hint = "Orders" },
					{ label = "Message", hint = "Write your message", multiline = true },
				},
				"Send to all",
				function(values)
					if request("guildBroadcast", values[1], values[2]) then
						State.say("Sent to every member")
						showGuild()
					end
				end
			)
		end, 150)
	end
	if SocialRules.can(g.myRank, "settings") then
		btn(tools, if g.open then "Make invite only" else "Open to all", function()
			task.spawn(function()
				if request("guildOpen", not g.open) then
					showGuild()
				end
			end)
		end, 150)
	end
	btn(tools, "Leave", function()
		Panels.confirm("Leave the guild?", function()
			task.spawn(function()
				if request("guildLeave") then
					showGuild()
				end
			end)
		end)
	end, 90, Ui.COLORS.bad:Lerp(Ui.COLORS.panelLight, 0.6))
end

-- Map buttons for whatever is selected.

local function transportForm(mine: any, theirs: any)
	local have = Panels.resourcesNow()
	local fields: { any } = {}
	for i = 1, 4 do
		table.insert(fields, {
			label = `{Resources.NAMES[i]} (you have {Ui.short(have[i])})`,
			hint = "0",
		})
	end
	openForm(`Send resources to {theirs.name}`, fields, "Send", function(values)
		local amounts = {}
		for i = 1, 4 do
			amounts[i] = math.max(0, math.floor(tonumber(values[i]) or 0))
		end
		if request("transport", mine.id, theirs.id, amounts) then
			State.say("Resources sent")
			Panels.close()
		end
	end)
end

local function forSelection(sel: any): { { any } }
	local out = {}
	if sel.kind == "fleet" then
		local f = State.fleets[sel.id]
		if not f then
			return out
		end
		if f.owner == State.userId and f.kind == "player" then
			table.insert(out, {
				"Rename",
				function()
					openForm(
						"Rename fleet",
						{
							{ label = `Name (up to {Config.FLEET_NAME_MAX} characters)`, default = f.name },
						},
						"Save",
						function(values)
							if request("renameFleet", f.id, values[1]) then
								Panels.close()
							end
						end
					)
				end,
			})
		elseif f.kind == "player" then
			table.insert(out, {
				"Profile",
				function()
					showProfile(f.owner, f.id)
				end,
			})
			table.insert(out, {
				"Message",
				function()
					compose(f.owner, f.name)
				end,
			})
			local myGuild = State.profile and State.profile.guild
			if myGuild and f.guild == myGuild and not f.move then
				local fx, fy = WorldView.fleetTile(f)
				for _, m in State.myFleets() do
					local mx, my = WorldView.fleetTile(m)
					if not m.move and Grid.edgeTouching(mx, my, fx, fy) then
						table.insert(out, {
							"Send res.",
							function()
								transportForm(m, f)
							end,
							Ui.COLORS.good:Lerp(Ui.COLORS.panelLight, 0.5),
						})
						break
					end
				end
			end
		end
	elseif sel.kind == "planet" then
		local g = guildView
		if g and not g.none and SocialRules.can(g.myRank, "mark") then
			local id = sel.id
			table.insert(out, {
				"Mark",
				function()
					local view = State.planets[id]
					local ours = view and view.guild == g.id
					task.spawn(function()
						if request("guildMark", id, if ours then "home" else "target") then
							State.say(if ours then "Marked as a home planet" else "Marked as a target")
							loadGuild()
						end
					end)
				end,
			})
		end
	end
	return out
end

-- Other screens (support tickets) use the same form sheet.
SocialScreens.openForm = openForm

function SocialScreens.init()
	Panels.sheets.form = formSheet
	Panels.sheets.profile = profileSheet
	Panels.sheets.friends = friendsSheet
	Panels.sheets.guild = guildSheet
	Panels.compose = compose
	table.insert(Hud.extraActions, forSelection)
	Net.on(Net.PUSHES.guild, function()
		task.spawn(function()
			loadGuild()
			reopenGuild()
		end)
	end)
	Net.on(Net.PUSHES.chat, function(msg: any)
		local g = guildView
		if g and not g.none and msg.g == g.id then
			table.insert(g.chat, msg)
			if Panels.current() == "guild" then
				Panels.refresh()
				return
			end
		end
		local blocked = State.profile
			and State.profile.blocked
			and State.profile.blocked[tostring(msg.fromId)]
		if msg.fromId ~= State.userId and not blocked then
			State.say(`{msg.from}: {msg.text}`)
		end
	end)
end

function SocialScreens.start()
	local top = Hud.topBar
	while not top do
		task.wait(0.2)
		top = Hud.topBar
	end
	Ui.button("Guild", showGuild, { Size = UDim2.new(0, 64, 1, 0), LayoutOrder = 4, Parent = top })
	Ui.button("Friends", showFriends, { Size = UDim2.new(0, 72, 1, 0), LayoutOrder = 5, Parent = top })
	-- Know the guild early, for map buttons and tags.
	while not State.profile do
		task.wait(0.5)
	end
	if State.profile.guild then
		loadGuild()
	end
end

return SocialScreens
