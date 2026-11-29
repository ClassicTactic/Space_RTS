--!strict
-- Saving to Roblox DataStores with session locks, so two servers never write the same
-- record at once. Every call retries with backoff. In Studio without API access the store
-- falls back to memory and warns once, so play-testing still works.

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Store = {}

Store.LOCK_TTL = 5 * 60 -- a lock older than this is treated as abandoned (server crashed)
Store.RETRIES = 5

local memory: { [string]: { [string]: any } } = {}
local memoryOnly = false
local warned = false

local function jobId(): string
	return if game.JobId ~= "" then game.JobId else "studio"
end

local function useMemory(reason: string)
	memoryOnly = true
	if not warned then
		warned = true
		warn(
			`[Store] Saving is off ({reason}). Turn on API access in Game Settings > Security to test saving.`
		)
	end
end

local function storeFor(name: string): DataStore?
	if memoryOnly then
		return nil
	end
	local ok, ds = pcall(DataStoreService.GetDataStore, DataStoreService, name)
	if not ok then
		useMemory(tostring(ds))
		return nil
	end
	return ds :: DataStore
end

local function isAccessError(err: string): boolean
	return string.find(err, "403") ~= nil
		or string.find(err, "StudioAccessToApis") ~= nil
		or string.find(err, "API access") ~= nil
		or string.find(err, "can't be accessed") ~= nil
end

-- UpdateAsync with retries. `fn` gets the old value and returns the new one (nil = no write).
function Store.update(name: string, key: string, fn: (old: any) -> any): (boolean, any)
	local ds = storeFor(name)
	if not ds then
		local bucket = memory[name] or {}
		memory[name] = bucket
		local new = fn(bucket[key])
		if new ~= nil then
			bucket[key] = new
		end
		return true, if new ~= nil then new else bucket[key]
	end
	local lastErr = ""
	for attempt = 1, Store.RETRIES do
		local ok, result = pcall(function()
			return (ds :: DataStore):UpdateAsync(key, fn)
		end)
		if ok then
			return true, result
		end
		lastErr = tostring(result)
		if RunService:IsStudio() and isAccessError(lastErr) then
			useMemory(lastErr)
			return Store.update(name, key, fn)
		end
		task.wait(math.min(2 ^ attempt, 16))
	end
	warn(`[Store] {name}/{key} failed: {lastErr}`)
	return false, nil
end

function Store.get(name: string, key: string): (boolean, any)
	local ds = storeFor(name)
	if not ds then
		local bucket = memory[name] or {}
		return true, bucket[key]
	end
	local lastErr = ""
	for attempt = 1, Store.RETRIES do
		local ok, result = pcall(function()
			return (ds :: DataStore):GetAsync(key)
		end)
		if ok then
			return true, result
		end
		lastErr = tostring(result)
		if RunService:IsStudio() and isAccessError(lastErr) then
			useMemory(lastErr)
			return Store.get(name, key)
		end
		task.wait(math.min(2 ^ attempt, 16))
	end
	warn(`[Store] {name}/{key} read failed: {lastErr}`)
	return false, nil
end

-- Takes the lock on a record and returns its data. Waits for another server's lock to
-- clear (or expire). Returns ok=false when the record couldn't be locked.
function Store.lockAndLoad(name: string, key: string): (boolean, any)
	for _ = 1, 8 do
		local blocked = false
		local ok, record = Store.update(name, key, function(old)
			local now = os.time()
			if old and old.lock and old.lock.job ~= jobId() and now - old.lock.at < Store.LOCK_TTL then
				blocked = true
				return nil
			end
			local rec = old or {}
			rec.lock = { job = jobId(), at = now }
			return rec
		end)
		if not ok then
			return false, nil
		end
		if not blocked then
			return true, record and record.data
		end
		task.wait(6)
	end
	return false, nil
end

-- Saves data under our lock. `release` drops the lock (the player left). Returns false if
-- another server holds the lock now, so this server must stop writing.
function Store.saveLocked(name: string, key: string, data: any, release: boolean): boolean
	local lost = false
	local ok = Store.update(name, key, function(old)
		if old and old.lock and old.lock.job ~= jobId() and os.time() - old.lock.at < Store.LOCK_TTL then
			lost = true
			return nil
		end
		return {
			lock = if release then nil else { job = jobId(), at = os.time() },
			data = data,
			savedAt = os.time(),
		}
	end)
	return ok and not lost
end

-- Deletes a record for good (account deletion).
function Store.remove(name: string, key: string): boolean
	local ds = storeFor(name)
	if not ds then
		local bucket = memory[name]
		if bucket then
			bucket[key] = nil
		end
		return true
	end
	local ok, err = pcall(function()
		(ds :: DataStore):RemoveAsync(key)
	end)
	if not ok then
		warn(`[Store] {name}/{key} delete failed: {err}`)
	end
	return ok
end

function Store.isMemoryOnly(): boolean
	return memoryOnly
end

return Store
