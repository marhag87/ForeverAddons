-- RideBell: Wuber's alert character hears about new summon requests and nothing else, and shows
-- them as a banner without the alert counter below it.
--
-- Wuber tells its alert character (a character on another account) about everything that happens
-- while you drive, all through one function, Wuber.Drive.Ring. This puts a stop in front of that
-- function and rings once for each player who asks for a summon: in public chat, by whisper or
-- through Wuber. That part works on the driving account, the counter part on the alert
-- character's. Nothing in Wuber's files changes.

local AGAIN = 120 -- seconds before the same player rings again
local ASKING = { lead = true, queued = true, invited = true } -- on the list, not picked up yet
-- Where a request came from. Not riders added by hand or found in the group, nor those another
-- window of the crew passed on: that window rings for them itself.
local ASKED = { public = true, whisper = true, wuber = true }

local W = Wuber
local DR = W and W.Drive
if not (DR and DR.Ring and W.Listen and W.Clean and W.Full and W.Me) then
	return -- Wuber changed: its own alerts stay as they are
end

---------------------------------------------------------------------------------------------
-- The alert character: the banner only. Clearing the count is what a click on the counter does.

if DR.BellAlert and DR.BellClear and W.OnLogin then
	local alert = DR.BellAlert
	function DR.BellAlert(...)
		local shown = alert(...)
		DR.BellClear()
		return shown
	end
	W.OnLogin(function() -- a count left from before, which Wuber shows at login
		DR.BellClear()
	end)
end

---------------------------------------------------------------------------------------------
-- The driving account: requests only.

local ring = DR.Ring
local rung = setmetatable({}, { __mode = "k" }) -- riders on Wuber's list that have rung
local rungAt = {} -- rider key -> when they last rang

function DR.Ring(text, force)
	if type(text) == "string" and text:find("^Test from ") then
		return ring(text, force) -- the Test button and /wuber drive bell test
	end
	return false
end

local function Announce(rider)
	if type(rider) ~= "table" or rung[rider] or not ASKED[rider.source] or not rider.key then
		return
	end
	local now = GetTime()
	if rungAt[rider.key] and now - rungAt[rider.key] < AGAIN then
		rung[rider] = true
		return
	end
	local text = ("%s: summon request from %s"):format(W.Full(W.Me()), rider.name or rider.key)
	if type(rider.msg) == "string" and rider.msg ~= "" then
		text = text .. ": " .. W.Clean(rider.msg, 80)
	end
	-- Refused while the alert character is offline: the next change to the list tries again.
	if ring(text) then
		rung[rider] = true
		rungAt[rider.key] = now
	end
end

-- While you're open, Wuber lists anyone who whispers you as a possible buyer, whatever they say.
local function IsChatter(rider)
	if rider.state ~= "lead" or rider.source ~= "whisper" or not DR.Classify then
		return false
	end
	local kind = DR.Classify(rider.msg)
	return kind == "other" or kind == "cancel"
end

W.Listen("DRIVE_REQUEST", Announce)

-- Wuber's list changed (at most once per frame or so): possible buyers only show up here.
W.Listen("DRIVE", function()
	for _, rider in pairs(DR.customers or {}) do
		if rider.state == "done" then
			rung[rider] = nil -- the next request of theirs is a new one
		elseif ASKING[rider.state] and not IsChatter(rider) then
			Announce(rider)
		end
	end
end)
