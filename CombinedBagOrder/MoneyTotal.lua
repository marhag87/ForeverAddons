-- Money Total
-- The gold of all your characters on this realm and faction, at the left end of the combined
-- bag's money bar, drawn like your own gold at its right end. Hovering it shows all your gold on
-- every realm and faction: this realm and faction first, character by character, then each other
-- realm and faction, then the total of everything. A realm and faction with more than 10
-- characters lists 8 and "..."; a click on the total lists them all while the mouse stays.
-- Reads Syndicator, so characters synced from your other account (SyndicatorSync) count too, and
-- characters whose gold Syndicator is set to hide don't. Only when Syndicator is enabled.

-- Pixels from the left end of the money bar. Blizzard puts your copper coin 13 in from the right
-- end, and the first digit here sits about 2 inside its frame, so 11 makes the gap from the
-- border to the digits look the same as from the copper coin to the border (measured on a
-- screenshot, 2026-12-09).
local GAP = 11
local ALL_TEXT = "All characters"
local LONG, SHORT = 10, 8 -- a realm and faction with more than LONG characters lists SHORT, then "..."

local total -- the money frame on the bag
local expanded = false -- every character listed: a click on the total, until the mouse leaves it

local function CurrentCharacter()
	return Syndicator.API.GetCurrentCharacter() or (UnitName("player") .. "-" .. GetNormalizedRealmName())
end

-- This character's realm as Syndicator names it: key and label. On Forever, where names are
-- unique per region, Syndicator uses the ruleset ("PvE") and the game's realm name is no match.
-- From this character's record, or else the end of Syndicator's key for them.
local function ThisRealm()
	local key = CurrentCharacter()
	local character = Syndicator.API.GetByCharacterFullName(key)
	local details = character and character.details
	if details and details.realmNormalized then
		return details.realmNormalized, details.realm or details.realmNormalized
	end
	local realm = key:match("%-([^%-]+)$") or ""
	return realm, realm
end

local function FactionName(faction)
	return _G["FACTION_" .. faction:upper()] or faction
end

local function Label(realm, faction)
	return realm ~= "" and (realm .. " " .. FactionName(faction)) or FactionName(faction)
end

-- Everyone with gold: { name, className, realm, realmKey, faction, money }. Your own gold is read
-- live; the rest is what Syndicator saved.
local function Characters()
	local current = CurrentCharacter()
	local list, seenCurrent = {}, false
	for _, key in ipairs(Syndicator.API.GetAllCharacters()) do
		local character = Syndicator.API.GetByCharacterFullName(key)
		local details = character and character.details or {}
		local isCurrent = key == current
		seenCurrent = seenCurrent or isCurrent
		local money = isCurrent and GetMoney() or (character and character.money)
		local hidden = details.show and details.show.gold == false
		if not hidden and type(money) == "number" and money > 0 then
			list[#list + 1] = {
				name = details.character or key:gsub("%-[^%-]*$", ""),
				className = details.className,
				realm = details.realm or details.realmNormalized or "",
				realmKey = details.realmNormalized or details.realm or "",
				faction = details.faction or "",
				money = money,
			}
		end
	end
	-- Syndicator hasn't recorded this character yet.
	if not seenCurrent and GetMoney() > 0 then
		local realmKey, realm = ThisRealm()
		list[#list + 1] = {
			name = UnitName("player"),
			className = select(2, UnitClass("player")),
			realm = realm,
			realmKey = realmKey,
			faction = UnitFactionGroup("player") or "",
			money = GetMoney(),
		}
	end
	return list
end

-- Characters by realm and faction: { label, money, characters }. This realm and faction comes
-- first, even when empty; the others follow by total. Characters go by gold, most first.
local function Groups()
	local faction = UnitFactionGroup("player") or ""
	local realmKey, realm = ThisRealm()
	local mine = { label = Label(realm, faction), money = 0, characters = {} }
	local groups, byKey = { mine }, { [realmKey .. "|" .. faction] = mine }
	for _, character in ipairs(Characters()) do
		local key = character.realmKey .. "|" .. character.faction
		local group = byKey[key]
		if not group then
			group = { label = Label(character.realm, character.faction), money = 0, characters = {} }
			byKey[key] = group
			groups[#groups + 1] = group
		end
		group.money = group.money + character.money
		table.insert(group.characters, character)
	end
	local function ByMoney(a, b)
		if a.money ~= b.money then
			return a.money > b.money
		end
		return (a.name or a.label) < (b.name or b.label)
	end
	for _, group in ipairs(groups) do
		table.sort(group.characters, ByMoney)
	end
	table.sort(groups, function(a, b)
		if (a == mine) ~= (b == mine) then
			return a == mine
		end
		return ByMoney(a, b)
	end)
	return groups
end

local function MoneyText(money)
	return GetMoneyString(money, true)
end

local function ClassColored(character)
	local color = character.className and C_ClassColor and C_ClassColor.GetClassColor(character.className)
	return color and color:WrapTextInColorCode(character.name) or character.name
end

-- This realm and faction as the title, with each character; the other realms and factions
-- greyed below it; then the total of everything. A long list is cut short unless expanded.
local function ShowTooltip(self)
	local groups = Groups()
	local all = 0
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	for i, group in ipairs(groups) do
		all = all + group.money
		local mine = i == 1
		if not mine then
			GameTooltip:AddLine(" ")
		end
		GameTooltip:AddDoubleLine(group.label, MoneyText(group.money), NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g,
			NORMAL_FONT_COLOR.b, HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
		local color = mine and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR
		local count = #group.characters
		local shown = (count > LONG and not expanded) and SHORT or count
		for n = 1, shown do
			local character = group.characters[n]
			GameTooltip:AddDoubleLine(mine and ClassColored(character) or character.name, MoneyText(character.money),
				color.r, color.g, color.b, color.r, color.g, color.b)
		end
		if shown < count then
			GameTooltip:AddLine("...", color.r, color.g, color.b)
		end
	end
	if #groups > 1 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(ALL_TEXT, MoneyText(all), HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g,
			HIGHLIGHT_FONT_COLOR.b, HIGHLIGHT_FONT_COLOR.r, HIGHLIGHT_FONT_COLOR.g, HIGHLIGHT_FONT_COLOR.b)
	end
	GameTooltip:Show()
end

local function Refresh()
	if total and total:IsVisible() then
		MoneyFrame_Update(total, Groups()[1].money)
	end
end

-- Blizzard's own small money frame, as a static amount with every coin shown like your gold
-- beside it ("Backpack" style), laid over the left end of the bar.
local function CreateTotal()
	local bar = ContainerFrameCombinedBags.MoneyFrame
	total = CreateFrame("Frame", "CombinedBagOrderMoneyTotal", bar, "SmallMoneyFrameTemplate")
	MoneyFrame_SetType(total, "STATIC")
	total.info = {
		UpdateFunc = function(self)
			return self.staticMoney
		end,
		collapse = 1,
		showSmallerCoins = "Backpack",
	}
	total:SetPoint("LEFT", bar, "LEFT", GAP, 0)
	total:SetFrameLevel(bar:GetFrameLevel() + 2) -- above the bar's border
	total:EnableMouse(true)
	total:SetScript("OnEnter", ShowTooltip)
	-- A click lists every character (a second click cuts it short again). Still only a tooltip:
	-- it goes when the mouse leaves, and the next hover starts short.
	total:SetScript("OnMouseUp", function(self, button)
		if button == "LeftButton" then
			expanded = not expanded
			ShowTooltip(self)
		end
	end)
	total:SetScript("OnLeave", function()
		expanded = false
		GameTooltip_Hide()
	end)
	total:HookScript("OnShow", Refresh)

	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_MONEY")
	events:SetScript("OnEvent", Refresh)
	-- A synced character's copy arriving or updating (the only event SyndicatorSync fires for one).
	Syndicator.CallbackRegistry:RegisterCallback("MailCacheUpdate", Refresh, total)
end

EventUtil.ContinueOnAddOnLoaded("Blizzard_UIPanels_Game", function()
	if not (Syndicator and Syndicator.API and ContainerFrameCombinedBags and ContainerFrameCombinedBags.MoneyFrame) then
		return
	end
	CreateTotal()
end)
