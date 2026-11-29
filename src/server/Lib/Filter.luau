--!strict
-- Every piece of text one player writes for others (transmissions, guild chat, guild and
-- fleet names) goes through Roblox's text filter before anyone else sees it.

local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Filter = {}

-- Returns the filtered text, or nil when it couldn't be checked (the caller refuses it).
function Filter.forEveryone(text: string, fromUserId: number): string?
	local ok, result = pcall(function()
		local r = TextService:FilterStringAsync(text, fromUserId, Enum.TextFilterContext.PublicChat)
		return r:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(result) == "string" then
		return result
	end
	if RunService:IsStudio() then
		-- The filter doesn't run in Studio test servers.
		return text
	end
	warn(`[Filter] {result}`)
	return nil
end

-- Collapses spaces and trims. Returns nil for empty text.
function Filter.tidy(text: string, maxChars: number): string?
	local t = string.gsub(string.gsub(text, "[%c]", " "), "%s+", " ")
	t = string.match(t, "^%s*(.-)%s*$") or ""
	if t == "" then
		return nil
	end
	if (utf8.len(t) or 0) > maxChars then
		local cut = utf8.offset(t, maxChars + 1)
		t = string.sub(t, 1, (cut or #t + 1) - 1)
	end
	return t
end

-- Like tidy, but keeps line breaks (transmission bodies).
function Filter.tidyBody(text: string, maxChars: number): string?
	local t = string.gsub(text, "[%z\1-\9\11-\31]", " ")
	t = string.match(t, "^%s*(.-)%s*$") or ""
	if t == "" then
		return nil
	end
	if (utf8.len(t) or 0) > maxChars then
		local cut = utf8.offset(t, maxChars + 1)
		t = string.sub(t, 1, (cut or #t + 1) - 1)
	end
	return t
end

return Filter
