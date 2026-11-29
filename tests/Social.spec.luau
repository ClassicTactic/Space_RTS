--!strict
local Social = require("../src/shared/Rules/Social")

local function guild(): any
	return {
		id = "g1",
		galaxy = 1,
		name = "Novas",
		tag = "NOV",
		leader = 1,
		open = true,
		created = 0,
		members = {
			["1"] = { name = "Lead", rank = "leader", power = 100, joined = 0 },
			["2"] = { name = "Off", rank = "officer", power = 50, joined = 0 },
			["3"] = { name = "Mem", rank = "member", power = 10, joined = 0 },
		},
		invites = {},
		homes = {},
		targets = {},
	}
end

return function(T)
	T.describe("Social", function()
		T.it("ranks gate guild tools", function()
			T.truthy(Social.can("member", "chat"))
			T.truthy(not (Social.can("member", "invite")))
			T.truthy(Social.can("officer", "mark"))
			T.truthy(not (Social.can("officer", "rank")))
			T.truthy(Social.can("leader", "broadcast"))
			T.truthy(not (Social.can(nil, "chat")))
		end)

		T.it("guild names and tags", function()
			T.equal(Social.nameProblem("Novas"), nil)
			T.truthy(Social.nameProblem("ab"))
			T.truthy(Social.nameProblem("ThirteenChars"))
			T.equal(Social.cleanTag("nov"), "NOV")
			T.equal(Social.cleanTag("NO"), nil)
			T.equal(Social.cleanTag("N-V"), nil)
		end)

		T.it("officer cap and handing over leadership", function()
			local g = guild()
			for i = 4, 8 do
				g.members[tostring(i)] = { name = `M{i}`, rank = "member", power = 0, joined = 0 }
			end
			for i = 4, 7 do
				T.equal(Social.rankProblem(g, 1, i, "officer"), nil)
				Social.setRank(g, 1, i, "officer")
			end
			T.truthy(Social.rankProblem(g, 1, 8, "officer")) -- 5 officers already
			T.truthy(Social.rankProblem(g, 2, 3, "officer")) -- officers can't change ranks
			Social.setRank(g, 1, 3, "leader")
			T.equal(g.leader, 3)
			T.equal(g.members["3"].rank, "leader")
			T.equal(g.members["1"].rank, "member") -- officer slots were full
		end)

		T.it("kicking only below your rank", function()
			local g = guild()
			T.equal(Social.kickProblem(g, 2, 3), nil)
			T.truthy(Social.kickProblem(g, 3, 2))
			T.truthy(Social.kickProblem(g, 2, 1))
			T.equal(Social.kickProblem(g, 1, 2), nil)
		end)

		T.it("the leader leaving hands the guild on", function()
			local g = guild()
			T.truthy(Social.removeMember(g, 1))
			T.equal(g.leader, 2)
			T.equal(g.members["2"].rank, "leader")
			Social.removeMember(g, 2)
			T.truthy(not (Social.removeMember(g, 3)))
		end)

		T.it("members sort online first, then rank, then power", function()
			local g = guild()
			local list = Social.sortedMembers(g, function(id)
				return id == 3
			end)
			T.equal(list[1].userId, 3)
			T.equal(list[2].userId, 1)
			T.equal(list[3].userId, 2)
			T.near(Social.guildPower(g), 160 / 3, 1e-9)
		end)

		T.it("transfers", function()
			T.equal(Social.transportWait(nil, 1000), 0)
			T.equal(Social.transportWait(900, 1000), 200)
			local a = Social.transferAmounts({ 10.7, 0, 5000, 3 }, { 100, 100, 200, 100 }) :: any
			T.equal(a[1], 10)
			T.equal(a[3], 200)
			T.equal(Social.transferAmounts({ 0, 0, 0, 0 }, { 1, 1, 1, 1 }), nil)
			T.equal(Social.transferAmounts({ -1, 0, 0, 0 }, { 1, 1, 1, 1 }), nil)
			T.equal(Social.transferAmounts({ 0 / 0, 0, 0, 0 }, { 1, 1, 1, 1 }), nil)
		end)

		T.it("chat links and mentions", function()
			local c = Social.coordinates("meet at 120, 45 then 300,12")
			T.equal(#c, 2)
			T.equal(c[1][1], 120)
			T.equal(c[2][2], 12)
			local m = Social.mentions("@Nova hold @Kai_2")
			T.equal(m[2], "Kai_2")
		end)
	end)
end
