--!strict
-- A tiny test helper for running the shared rules under Lune, outside Roblox.

local Test = {}

local failures = 0
local passes = 0
local current = ""

function Test.describe(name: string, fn: () -> ())
	current = name
	fn()
end

function Test.it(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passes += 1
	else
		failures += 1
		print(`FAIL  {current} > {name}\n      {err}`)
	end
end

local function show(v: any): string
	if type(v) == "table" then
		local parts = {}
		for _, x in v do
			table.insert(parts, show(x))
		end
		return "{ " .. table.concat(parts, ", ") .. " }"
	end
	return tostring(v)
end

function Test.equal(actual: any, expected: any, msg: string?)
	if actual ~= expected then
		error(`{msg or "values differ"}: expected {show(expected)}, got {show(actual)}`, 2)
	end
end

function Test.near(actual: number, expected: number, msg: string?)
	if math.abs(actual - expected) > 1e-6 * math.max(1, math.abs(expected)) then
		error(`{msg or "numbers differ"}: expected {expected}, got {actual}`, 2)
	end
end

function Test.list(actual: { any }, expected: { any }, msg: string?)
	local same = #actual == #expected
	if same then
		for i = 1, #expected do
			local a, e = actual[i], expected[i]
			if type(a) == "number" and type(e) == "number" then
				if math.abs(a - e) > 1e-6 * math.max(1, math.abs(e)) then
					same = false
				end
			elseif a ~= e then
				same = false
			end
		end
	end
	if not same then
		error(`{msg or "lists differ"}: expected {show(expected)}, got {show(actual)}`, 2)
	end
end

function Test.truthy(v: any, msg: string?)
	if not v then
		error(msg or "expected a truthy value", 2)
	end
end

function Test.summary(): number
	print(`{passes} passed, {failures} failed`)
	return failures
end

return Test
