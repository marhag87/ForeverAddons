-- HandInXP: the experience waiting in your finished quests, on Blizzard's experience bar after
-- what you have: first the quests handed in in the zone you're in, then the rest.

-- The same hue as the bar, which is blue while you're rested and purple otherwise, but leaning
-- away from it, so they're told apart from it and from the dim blue of your rested experience.
-- They change where that ends.
local COLORS = {
	rested = { zone = { 0.35, 1, 0.95 }, rest = { 0.1, 0.6, 0.6 } },
	normal = { zone = { 1, 0.55, 0.85 }, rest = { 0.65, 0.3, 0.55 } },
}
-- Blizzard's lightest fill, which takes a colour once its own is out.
local FILL = "UI-HUD-ExperienceBar-Fill-Reputation-Faction-Yellow"
local DELAY = 0.2 -- seconds: the quest log reports in bursts

-- The zone you're in, from inside a cave or a building too.
local function ZoneMap()
	local map = C_Map.GetBestMapForUnit("player")
	local info = map and C_Map.GetMapInfo(map)
	while info and info.mapType > Enum.UIMapType.Zone do
		local parent = C_Map.GetMapInfo(info.parentMapID)
		if not parent or parent.mapType < Enum.UIMapType.Zone then
			break -- a dungeon right under its continent
		end
		info = parent
	end
	return info and info.mapID or map
end

-- Ready to hand in. A quest with nothing to do but talk to someone may not count as complete.
local function Finished(index, info)
	local id = info.questID
	if C_QuestLog.IsFailed(id) then
		return false
	end
	return C_QuestLog.IsComplete(id) or C_QuestLog.ReadyForTurnIn(id)
		or GetNumQuestLeaderBoards(index) == 0 and not info.startEvent
			and GetMoney() >= (C_QuestLog.GetRequiredMoney(id) or 0)
end

local asked = {} -- quest id -> true once its rewards have been asked for

local function RewardXP(id)
	if HaveQuestRewardData and not HaveQuestRewardData(id) and not asked[id] then
		asked[id] = true
		C_QuestLog.RequestLoadQuestByID(id) -- QUEST_DATA_LOAD_RESULT brings us back
	end
	return (GetQuestLogRewardXP(id)) or 0
end

-- Your finished quests: a list of { id, title, xp, here }, and the experience here and elsewhere.
local function FinishedQuests()
	local map, here = ZoneMap(), {}
	-- What the zone's own map shows; for a finished quest, that's where to hand it in.
	for _, quest in ipairs(map and C_QuestLog.GetQuestsOnMap(map) or {}) do
		here[quest.questID] = true
	end
	local list, zoneXP, restXP = {}, 0, 0
	for index = 1, (C_QuestLog.GetNumQuestLogEntries()) do
		local info = C_QuestLog.GetInfo(index)
		if info and not info.isHeader and not info.isHidden and Finished(index, info) then
			local id = info.questID
			-- true: where it ends, not the next step on the way there.
			local quest = { id = id, title = info.title, xp = RewardXP(id),
				here = here[id] or map ~= nil and GetQuestUiMapID(id, true) == map }
			list[#list + 1] = quest
			if quest.here then
				zoneXP = zoneXP + quest.xp
			else
				restXP = restXP + quest.xp
			end
		end
	end
	return list, zoneXP, restXP, map
end

--------------------------------------------------------------------------------
-- On the bar
--------------------------------------------------------------------------------

local bars -- { bar = Blizzard's status bar, zone, rest = { rested, normal = our textures } }

-- The experience bar can be in either of Blizzard's two places, each with a bar of its own.
local function FindBars()
	bars = {}
	for _, container in ipairs(StatusTrackingBarManager.barContainers) do
		local bar = container.bars[StatusTrackingBarInfo.BarsEnum.Experience]
		if bar then
			local entry = { bar = bar.StatusBar }
			for _, part in ipairs({ "zone", "rest" }) do
				entry[part] = {}
				for _, state in ipairs({ "rested", "normal" }) do
					-- Above the bar's background, below its fill and the lines across it.
					local texture = bar.StatusBar:CreateTexture(nil, "BACKGROUND", nil, 2)
					texture:SetAtlas(FILL)
					texture:SetDesaturated(true)
					texture:SetVertexColor(unpack(COLORS[state][part]))
					texture:Hide()
					entry[part][state] = texture
				end
			end
			bars[#bars + 1] = entry
		end
	end
end

-- Fills the bar between two parts of it (0-1), or nothing.
local function Fill(texture, bar, from, to)
	from, to = math.min(from, 1), math.min(to, 1)
	if to <= from then
		texture:Hide()
		return
	end
	local width = bar:GetWidth()
	texture:ClearAllPoints()
	texture:SetPoint("TOPLEFT", bar, "TOPLEFT", from * width, 0)
	texture:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", from * width, 0)
	texture:SetWidth((to - from) * width)
	texture:SetTexCoord(from, to, 0, 1)
	texture:Show()
end

-- Fills it in two colours, changing where your rested experience ends.
local function FillPart(textures, bar, from, to, restedEnd)
	local change = math.min(math.max(from, restedEnd), to)
	Fill(textures.rested, bar, from, change)
	Fill(textures.normal, bar, change, to)
end

local function Refresh()
	if not bars then
		FindBars()
	end
	local xp, max = UnitXP("player"), UnitXPMax("player")
	local _, zoneXP, restXP = FinishedQuests()
	if max == 0 then
		zoneXP, restXP, max = 0, 0, 1
	end
	local restedEnd = (xp + (GetXPExhaustion() or 0)) / max
	for _, entry in ipairs(bars) do
		FillPart(entry.zone, entry.bar, xp / max, (xp + zoneXP) / max, restedEnd)
		FillPart(entry.rest, entry.bar, (xp + zoneXP) / max, (xp + zoneXP + restXP) / max, restedEnd)
	end
end

local pending = false
local function Soon()
	if pending then
		return
	end
	pending = true
	C_Timer.After(DELAY, function()
		pending = false
		Refresh()
	end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({
	"PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION",
	"QUEST_LOG_UPDATE", "QUEST_POI_UPDATE", "QUEST_DATA_LOAD_RESULT",
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
}) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", Soon)

--------------------------------------------------------------------------------
-- /hxp: the numbers behind the bar
--------------------------------------------------------------------------------

SLASH_HANDINXP1 = "/hxp"
SLASH_HANDINXP2 = "/handinxp"
SlashCmdList.HANDINXP = function()
	local list, zoneXP, restXP, map = FinishedQuests()
	local info = map and C_Map.GetMapInfo(map)
	local max = math.max(UnitXPMax("player"), 1)
	local function Percent(xp)
		return ("%s (%.1f%%)"):format(BreakUpLargeNumbers(xp), xp / max * 100)
	end
	print(("|cffffd100HandInXP:|r %s in %s, %s in all."):format(Percent(zoneXP), info and info.name or "this zone",
		Percent(zoneXP + restXP)))
	for _, quest in ipairs(list) do
		local place = C_Map.GetMapInfo(GetQuestUiMapID(quest.id, true) or 0)
		print(("  %s: %s, %s"):format(quest.title, BreakUpLargeNumbers(quest.xp),
			quest.here and "here" or place and place.name or "place not known"))
	end
end
