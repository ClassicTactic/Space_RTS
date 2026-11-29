--!strict
-- A minimal signal so systems and controllers can react to each other without circular requires.

export type Signal<T...> = {
	connect: (self: Signal<T...>, fn: (T...) -> ()) -> () -> (),
	fire: (self: Signal<T...>, T...) -> (),
	wait: (self: Signal<T...>) -> T...,
	handlers: { (T...) -> () },
}

local Signal = {}

local function connect<T...>(self: Signal<T...>, fn: (T...) -> ()): () -> ()
	table.insert(self.handlers, fn)
	return function()
		local i = table.find(self.handlers, fn)
		if i then
			table.remove(self.handlers, i)
		end
	end
end

local function fire<T...>(self: Signal<T...>, ...: T...)
	for _, fn in table.clone(self.handlers) do
		task.spawn(fn, ...)
	end
end

-- Yields the calling thread until the next fire, and returns what was fired.
local function wait<T...>(self: Signal<T...>): T...
	local thread = coroutine.running()
	local disconnect: () -> ()
	disconnect = connect(self, function(...)
		disconnect()
		task.spawn(thread, ...)
	end)
	return coroutine.yield()
end

function Signal.new<T...>(): Signal<T...>
	return {
		handlers = {},
		connect = connect,
		fire = fire,
		wait = wait,
	} :: any
end

return Signal
