--!strict
-- Guilds, transmissions, friends and blocks. Source: GDD "Guild Features" and
-- "Social & Communication".

local Social = {}

Social.GUILD_MAX = 100 -- players per guild, leader included
Social.OFFICERS_MAX = 5
Social.NAME_MAX = 12 -- full guild name
Social.TAG_LEN = 3 -- guild tag shown on the map and on profiles
Social.TRANSPORT_EVERY = 5 * 60 -- a player can receive a transfer once every 5 minutes
Social.CHAT_MAX = 200 -- characters per guild chat message
Social.CHAT_KEEP = 50 -- guild chat messages kept
Social.SUBJECT_MAX = 40
Social.BODY_MAX = 600
Social.FRIENDS_MAX = 200
Social.BLOCKED_MAX = 200
Social.FLEET_NAME_MAX = 16
Social.MARKS_MAX = 20 -- home or target planets a guild can mark

-- What each rank may do.
Social.RANKS = { "member", "officer", "leader" }
Social.CAN = {
	chat = "member",
	transport = "member",
	leave = "member",
	invite = "officer",
	kick = "officer", -- members only; the leader can remove officers too
	mark = "officer", -- home and target planets
	broadcast = "officer", -- one transmission to every member
	rank = "leader", -- promote, demote, hand over leadership
	settings = "leader",
}

return Social
