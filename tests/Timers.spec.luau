--!strict
local Timers = require("../src/shared/Rules/Timers")

return function(T)
	T.describe("Timers", function()
		T.it("works out progress from timestamps alone", function()
			local t = Timers.new(1000, 600)
			T.equal(Timers.isDone(t, 1599), false)
			T.equal(Timers.isDone(t, 1600), true)
			T.near(Timers.progress(t, 1300), 0.5)
			T.near(Timers.remaining(t, 1300), 300)
			T.near(Timers.remaining(t, 99999), 0)
		end)
		T.it("takes speed-ups off the end", function()
			local t = Timers.speedUp(Timers.new(0, 600), 500)
			T.near(Timers.remaining(t, 0), 100)
			T.near(Timers.remaining(Timers.speedUp(t, 9999), 0), 0)
		end)
		T.it("refills fold charges one at a time, 3 hours each", function()
			local H = 3600
			local c = { full = 2, fillingSince = 0 }
			local after1 = Timers.spendCharge(c, 0, 2, 3 * H) :: Timers.Charges
			T.equal(after1.full, 1)
			local after2 = Timers.spendCharge(after1, 1 * H, 2, 3 * H) :: Timers.Charges
			T.equal(after2.full, 0)
			T.equal(Timers.spendCharge(after2, 2 * H, 2, 3 * H), nil)
			local full, nextAt = Timers.chargesNow(after2, 3 * H, 2, 3 * H)
			T.equal(full, 1)
			T.equal(nextAt, 6 * H)
			T.equal((Timers.chargesNow(after2, 6 * H, 2, 3 * H)), 2)
		end)
	end)
end
