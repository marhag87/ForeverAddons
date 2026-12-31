-- Provisions: keeps track of the consumables you bring to raids. This file holds your set and
-- everything worked out from it: what's in your bags, which buffs are on you, what's still to
-- buy, and the reminders shown on Upkeep's row. Windows.lua draws it.
--
-- It knows no consumables of its own. You add them, the game tells the rest (name, icon,
-- cooldown, whether it can be bought), and what buff an item gives is learnt the first time you
-- use it. The one exception is the five items handed in for in the Blasted Lands (SPECIAL).
local ADDON, ns = ...

local LOW = 10 * 60          -- remind with this many seconds left, unless a line says otherwise
local LONG = 2 * 60          -- shorter auras aren't a buff to keep up (eating, a potion's effect)
local MAX_REMINDERS = 5
local WATCH = 45             -- seconds after using an item in which its buff may show up
local SLOTS = { 16, 17 }     -- main hand and off hand
local BIND_ON_PICKUP, BIND_QUEST = 1, 4
local CLASS_CONSUMABLE = Enum and Enum.ItemClass and Enum.ItemClass.Consumable or 0
local CLASS_WEAPON = Enum and Enum.ItemClass and Enum.ItemClass.Weapon or 2
-- Consumable subclasses: potions and bandages are carried rather than kept up, and an item
-- enhancement goes on a weapon.
local CARRIED = { [1] = true, [7] = true }
local ON_WEAPON = { [6] = true, [15] = true }
local UNITS = {
	sec = 1, secs = 1, min = 60, mins = 60, hr = 3600, hrs = 3600, hour = 3600, hours = 3600,
	day = 86400, days = 86400,
}

-- The Blasted Lands items. Each is unique and binds when picked up, so what can be bought is
-- the parts to hand in. Only one of the five buffs can be on you, and they share a cooldown.
local SNICKERFANG, LUNG, PINCER, BRAIN, GIZZARD = 8391, 8392, 8393, 8394, 8396
local SPECIAL = {
	[8410] = { aura = 10667, parts = { { SNICKERFANG, 3 }, { LUNG, 2 }, { PINCER, 1 } } }, -- R.O.I.D.S.
	[8411] = { aura = 10668, parts = { { LUNG, 3 }, { PINCER, 2 }, { BRAIN, 1 } } }, -- Lung Juice Cocktail
	[8412] = { aura = 10669, parts = { { PINCER, 3 }, { GIZZARD, 2 }, { LUNG, 1 } } }, -- Ground Scorpok Assay
	[8423] = { aura = 10692, parts = { { BRAIN, 10 }, { GIZZARD, 2 } } }, -- Cerebral Cortex Compound
	[8424] = { aura = 10693, parts = { { GIZZARD, 10 }, { SNICKERFANG, 2 } } }, -- Gizzard Gum
}

-- ProvisionsCharDB: lines (your set, in order of priority: { items = {ids}, bring = n,
-- kind = "buff" or "carry", low = seconds }), mail (bought
-- and not collected yet, for when Syndicator isn't there).
-- ProvisionsDB: learned (item id -> { aura = spell id }, { enchant = name } or { none = true }),
-- remind ("always", for trying it outside raids), minimap, and where the windows were left.
local db, shared = { lines = {}, mail = {} }, { learned = {} } -- until they've loaded

local function isSecret(v)
	return issecretvalue ~= nil and issecretvalue(v) == true
end

local function InCombat()
	return InCombatLockdown() or UnitAffectingCombat("player") == true
end

--------------------------------------------------------------------------------
-- Items
--------------------------------------------------------------------------------

local function Bags(id)
	local n = C_Item.GetItemCount(id)
	return not isSecret(n) and tonumber(n) or 0
end
ns.Bags = Bags

local function Bank(id)
	local n = C_Item.GetItemCount(id, true)
	return math.max(0, (not isSecret(n) and tonumber(n) or 0) - Bags(id))
end

-- The item's name; asks for it and gives a stand-in while the game hasn't loaded it.
local requested = {}
function ns.Name(id)
	local name = C_Item.GetItemNameByID(id)
	if name and not isSecret(name) then
		return name
	end
	if not requested[id] then
		requested[id] = true
		C_Item.RequestLoadItemDataByID(id)
	end
	return "Item " .. id
end

function ns.Icon(id)
	return C_Item.GetItemIconByID(id) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

function ns.LineName(line)
	local names = {}
	for i, id in ipairs(line.items) do
		names[i] = ns.Name(id)
	end
	return table.concat(names, " or ")
end

-- The spell using the item casts; nil until the game has loaded it, or for no use.
local function UseSpell(id)
	local _, spell = C_Item.GetItemSpell(id)
	return not isSecret(spell) and tonumber(spell) or nil
end

local function Class(id)
	local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(id)
	return class, subclass
end

-- Whether it can be bought: not when it binds as it's picked up.
local function Buyable(id)
	if SPECIAL[id] then
		return false
	end
	local bind = select(14, C_Item.GetItemInfo(id))
	return bind ~= BIND_ON_PICKUP and bind ~= BIND_QUEST
end
ns.Buyable = Buyable

local function OnCooldown(id)
	local start, duration = C_Item.GetItemCooldown(id)
	if isSecret(start) or isSecret(duration) or not start or not duration then
		return false
	end
	-- 1.5 seconds or less is only the global cooldown.
	return duration > 1.5 and start + duration > GetTime()
end

local function HasWeapon(slot)
	local id = GetInventoryItemID("player", slot)
	return id ~= nil and not isSecret(id) and Class(id) == CLASS_WEAPON
end

--------------------------------------------------------------------------------
-- What's on you. Read out of combat only: in combat buffs are hidden from addons, and the
-- last reading stands, running out by the clock.
--------------------------------------------------------------------------------

local auras           -- spell id -> { ends, length, mine }, long ones; nil before a reading
local short = {}      -- spell id -> true for the others, such as the one while you eat
local weapons = {}    -- slot -> { enchant name -> ends }

-- How many buffs Blizzard's buff frame shows on you, or nil if it can't tell: hidden or
-- collapsed, it proves nothing.
local function ShownBuffs()
	local ok, n = pcall(function()
		if not BuffFrame:IsVisible() or BuffFrame.IsExpanded and not BuffFrame:IsExpanded() then
			return nil
		end
		local count = 0
		for _, child in ipairs({ BuffFrame.AuraContainer:GetChildren() }) do
			if not isSecret(child.auraType) and child.auraType == "Buff" and child:IsShown() then
				count = count + 1
			end
		end
		return count
	end)
	return ok and n or nil
end

local function ReadAuras()
	local long, brief, n = {}, {}, 0
	local ok = pcall(function()
		for i = 1, 60 do
			local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
			if a == nil then
				break
			end
			if isSecret(a) or isSecret(a.spellId) or isSecret(a.expirationTime) or isSecret(a.duration) then
				error("hidden")
			end
			n = n + 1
			local ends, length = a.expirationTime or 0, a.duration or 0
			if length == 0 or length >= LONG then
				long[a.spellId] = {
					ends = ends > 0 and ends or math.huge,
					length = length,
					mine = not isSecret(a.sourceUnit) and a.sourceUnit == "player",
				}
			else
				brief[a.spellId] = true
			end
		end
	end)
	-- Hidden, or some of it held back: keep what was read before.
	if ok and n >= (ShownBuffs() or 0) then
		auras, short = long, brief
	end
end

-- Temporary enchants, by the lines on the weapon's tooltip: "Weighted +8 (30 min)". They
-- give whole minutes, so an end already read is kept while it still fits.
local function ReadWeapons()
	for _, slot in ipairs(SLOTS) do
		if not HasWeapon(slot) then
			weapons[slot] = nil
		else
			local data = C_TooltipInfo.GetInventoryItem("player", slot)
			local old, found, readable = weapons[slot] or {}, {}, false
			for _, line in ipairs(data and data.lines or {}) do
				local text = line.leftText
				if type(text) == "string" and not isSecret(text) then
					readable = true
					local name, amount, unit = text:match("^(.-) %((%d+) (%a+)%)")
					if name and UNITS[unit] then
						local ends = GetTime() + tonumber(amount) * UNITS[unit]
						local before = old[name]
						if before and math.abs(before - ends) <= 60 then
							ends = before
						end
						found[name] = ends
					end
				end
			end
			if readable then
				weapons[slot] = found
			end
		end
	end
end

local function Learned(id)
	local l = shared.learned[id]
	return type(l) == "table" and l or {}
end

local function OnWeapon(id)
	if Learned(id).enchant then
		return true
	end
	local class, subclass = Class(id)
	return class == CLASS_CONSUMABLE and ON_WEAPON[subclass] == true
end

-- When an item's buff ends (math.huge if it doesn't), and how long it lasts if that's known;
-- nil if it isn't on you. A weapon enchant has to be on every weapon you hold.
local function ItemEnds(id)
	local learned = Learned(id)
	if OnWeapon(id) then
		local first
		for _, slot in ipairs(SLOTS) do
			if weapons[slot] then
				local ends = learned.enchant and weapons[slot][learned.enchant]
				if not ends or ends <= GetTime() then
					return nil
				end
				first = math.min(first or math.huge, ends)
			end
		end
		return first
	end
	local spell = SPECIAL[id] and SPECIAL[id].aura or learned.aura or UseSpell(id)
	local a = auras and spell and auras[spell]
	if a and a.ends > GetTime() then
		return a.ends, a.length
	end
end

-- A line's state: "up" with its end and how long before that to remind you, "low" with the
-- same, "missing", "none" for something seen to leave no lasting buff, or nil before anything
-- could be read. Any one of the alternatives will do.
function ns.State(line)
	if not auras then
		return nil
	end
	local ends, length
	local none = true
	for _, id in ipairs(line.items) do
		local e, l = ItemEnds(id)
		if e and e > (ends or 0) then
			ends, length = e, l
		end
		none = none and Learned(id).none == true
	end
	if ends then
		local low = line.low
		if not low then
			low = LOW
			if length and length > 0 then
				low = math.min(low, length / 3)
			end
		end
		return ends - GetTime() <= low and "low" or "up", ends, low
	end
	return none and "none" or "missing"
end

--------------------------------------------------------------------------------
-- Learning what an item does. Most put a buff on you with the item's own spell. Food and
-- sharpening stones don't, so after a use, whatever new buff of yours or new enchant on your
-- weapon shows up is it.
--------------------------------------------------------------------------------

local itemOf = {} -- use spell -> item id, for the items in your set
local sent = {}   -- castGUID -> when it was sent
local watch       -- { item, spell, sent, auras, weapons, casts, ends, ate }

local function Copy(t)
	local c = {}
	for k, v in pairs(t or {}) do
		c[k] = type(v) == "table" and Copy(v) or v
	end
	return c
end

local function Learn(id, what)
	shared.learned[id] = what
	watch = nil
end

-- Whether an end is later than the one before it, by more than readings differ.
local function Renewed(ends, before)
	return not before or (ends > before + 90 and ends < math.huge)
end

local function CheckWatch()
	if not (watch and auras) then
		return
	end
	if short[watch.spell] then
		watch.ate = true
	end
	local own = auras[watch.spell]
	if own then
		Learn(watch.item, { aura = watch.spell })
		return
	end
	for _, slot in ipairs(SLOTS) do
		for name, ends in pairs(weapons[slot] or {}) do
			if Renewed(ends, (watch.weapons[slot] or {})[name]) then
				Learn(watch.item, { enchant = name })
				return
			end
		end
	end
	for spell, a in pairs(auras) do
		local before = watch.auras[spell]
		if a.mine and not watch.casts[spell] and Renewed(a.ends, before and before.ends) then
			Learn(watch.item, { aura = spell })
			return
		end
	end
	if GetTime() >= watch.ends then
		-- Food may have been interrupted, so it proves nothing.
		if watch.sent and not watch.ate then
			Learn(watch.item, { none = true })
		else
			watch = nil
		end
	end
end

local function OnCast(spell, wasSent)
	if watch and spell ~= watch.spell then
		watch.casts[spell] = true
	end
	local id = itemOf[spell]
	if not id or SPECIAL[id] or InCombat() or not auras then
		return
	end
	local learned = Learned(id)
	if learned.aura or learned.enchant then
		return
	end
	watch = {
		item = id, spell = spell, sent = wasSent, auras = Copy(auras), weapons = Copy(weapons),
		casts = {}, ends = GetTime() + WATCH,
	}
end

--------------------------------------------------------------------------------
-- Your set
--------------------------------------------------------------------------------

function ns.Lines()
	return db.lines
end

-- The lines of one kind, in order.
function ns.Section(kind)
	local out = {}
	for _, line in ipairs(db.lines) do
		if (line.kind == "carry") == (kind == "carry") then
			out[#out + 1] = line
		end
	end
	return out
end

local function Find(id)
	for i, line in ipairs(db.lines) do
		for k, item in ipairs(line.items) do
			if item == id then
				return line, i, k
			end
		end
	end
end
ns.Find = Find

local function Changed()
	for spell in pairs(itemOf) do
		itemOf[spell] = nil
	end
	for _, line in ipairs(db.lines) do
		for _, id in ipairs(line.items) do
			local spell = UseSpell(id)
			if spell then
				itemOf[spell] = id
			end
		end
	end
	ns.Refresh()
end

-- Adds a line for an item, or several that serve the same purpose. Without a kind it goes by
-- the type of item; without an amount to bring, by how many you have now. Items already in
-- the set only take over a kind or an amount that was given.
function ns.Add(items, kind, bring)
	local fresh, line = {}, nil
	for _, id in ipairs(items) do
		local there = Find(id)
		line = line or there
		if not there then
			fresh[#fresh + 1] = id
		end
	end
	if line then
		for _, id in ipairs(fresh) do
			line.items[#line.items + 1] = id
		end
		line.kind, line.bring = kind or line.kind, bring or line.bring
	else
		local have = 0
		for _, id in ipairs(fresh) do
			have = have + Bags(id)
		end
		if not kind then
			local class, subclass = Class(fresh[1])
			kind = class == CLASS_CONSUMABLE and CARRIED[subclass] and "carry" or "buff"
		end
		line = { items = fresh, kind = kind, bring = bring or math.max(1, have) }
		db.lines[#db.lines + 1] = line
	end
	Changed()
	return line
end

-- Makes an item another choice for a line, taking it off the line it was on.
function ns.AddAlternative(line, id)
	local there, i, k = Find(id)
	if there == line then
		return
	end
	if there then
		table.remove(there.items, k)
		if #there.items == 0 then
			table.remove(db.lines, i)
		end
	end
	line.items[#line.items + 1] = id
	Changed()
end

function ns.RemoveItem(line, id)
	for k, item in ipairs(line.items) do
		if item == id and #line.items > 1 then
			table.remove(line.items, k)
			break
		end
	end
	Changed()
end

-- Takes a line off the set and returns where it was, for Restore.
function ns.Remove(line)
	for i, l in ipairs(db.lines) do
		if l == line then
			table.remove(db.lines, i)
			Changed()
			return i
		end
	end
end

-- Puts a removed line back, without items that were added again since.
function ns.Restore(line, i)
	for k = #line.items, 1, -1 do
		if Find(line.items[k]) then
			table.remove(line.items, k)
		end
	end
	if #line.items > 0 then
		table.insert(db.lines, math.min(i, #db.lines + 1), line)
	end
	Changed()
end

-- Moves a line to a place among the lines of a kind: 1 is before the first of them, as they
-- stand now, and one past the last is the end.
function ns.Move(line, kind, place)
	local sections = { buff = {}, carry = {} }
	for _, k in ipairs({ "buff", "carry" }) do
		local list = ns.Section(k)
		for i = 1, #list + 1 do
			if k == kind and i == place then
				table.insert(sections[k], line)
			end
			if list[i] and list[i] ~= line then
				table.insert(sections[k], list[i])
			end
		end
	end
	line.kind = kind
	local lines = sections.buff
	for _, l in ipairs(sections.carry) do
		lines[#lines + 1] = l
	end
	db.lines = lines
	Changed()
end

function ns.SetBring(line, n)
	line.bring = math.max(0, math.min(999, math.floor(n)))
	Changed()
end

function ns.SetLow(line, seconds)
	line.low = seconds
	Changed()
end

-- Splits "13452x4 246947/246948x8 [link]x2" into { items = {ids}, bring = n } each.
function ns.Parse(text)
	text = text:gsub("|r|c", "|r |c")
	text = text:gsub("|c[^|]*|Hitem:(%d+)[^|]*|h.-|h|r", "%1")
	text = text:gsub("|Hitem:(%d+)[^|]*|h.-|h", "%1")
	local out, bad = {}, {}
	for word in text:gmatch("[^%s,]+") do
		local ids, bring = word:match("^([%d/]+)[xX](%d+)$")
		ids = ids or word:match("^[%d/]+$")
		local items = {}
		for digits in (ids or ""):gmatch("%d+") do
			local id = tonumber(digits)
			if id > 0 and C_Item.GetItemInfoInstant(id) then
				items[#items + 1] = id
			else
				items = {}
				break
			end
		end
		if #items > 0 then
			out[#out + 1] = { items = items, bring = tonumber(bring) }
		else
			bad[#bad + 1] = word
		end
	end
	return out, bad
end

--------------------------------------------------------------------------------
-- What's still to buy
--------------------------------------------------------------------------------

local function SyndicatorAPI()
	local api = type(Syndicator) == "table" and Syndicator.API
	if api and api.IsReady and api.IsReady() and api.GetCurrentCharacter then
		return api
	end
end

-- Bought or sent to you and still in the mail: item id -> count. Syndicator knows if it's
-- there, and otherwise the purchases seen here do.
local function Mail()
	local api = SyndicatorAPI()
	local character = api and api.GetByCharacterFullName(api.GetCurrentCharacter())
	if not (character and character.mail) then
		return db.mail
	end
	local mail = {}
	for _, item in pairs(character.mail) do
		if item.itemID then
			mail[item.itemID] = (mail[item.itemID] or 0) + (item.itemCount or 1)
		end
	end
	return mail
end

-- How many of an item your other characters on this realm and faction hold.
local function OnAlts(id)
	local api = SyndicatorAPI()
	if not api then
		return 0
	end
	local ok, info = pcall(api.GetInventoryInfoByItemID, id, true, true)
	local me = api.GetCurrentCharacter()
	local n = 0
	for _, c in ipairs(ok and info and info.characters or {}) do
		if (c.character or "") .. "-" .. (c.realmNormalized or "") ~= me then
			n = n + (c.bags or 0) + (c.bank or 0) + (c.mail or 0)
		end
	end
	return n
end

-- How many more of a Blasted Lands item the parts in your bags will get you.
local function HandIns(id)
	local n = math.huge
	for _, part in ipairs(SPECIAL[id].parts) do
		n = math.min(n, math.floor(Bags(part[1]) / part[2]))
	end
	return n
end

-- How many of a line you have with you, counting hand-ins you hold the parts for.
function ns.Have(line)
	local n = 0
	for _, id in ipairs(line.items) do
		n = n + Bags(id) + (SPECIAL[id] and HandIns(id) or 0)
	end
	return n
end

-- The shopping list, in the order of your set: { ids = {items that will do, the ones to buy
-- first}, need, bank, alts, part (it's for a hand-in), farm (it can't be bought) }. The ones
-- that can't be bought come last.
function ns.ToBuy()
	local mail = Mail()
	local list, parts = {}, {}
	for _, line in ipairs(db.lines) do
		local held, special = 0, nil
		local buy, farm = {}, {}
		for _, id in ipairs(line.items) do
			held = held + Bags(id) + (mail[id] or 0)
			if SPECIAL[id] then
				special = special or id
			else
				local to = Buyable(id) and buy or farm
				to[#to + 1] = id
			end
		end
		local need = line.bring - held
		if need > 0 and #buy == 0 and special then
			for _, part in ipairs(SPECIAL[special].parts) do
				local row = parts[part[1]]
				if not row then
					row = { ids = { part[1] }, need = 0, part = true }
					parts[part[1]] = row
					list[#list + 1] = row
				end
				row.need = row.need + need * part[2]
			end
		elseif need > 0 then
			list[#list + 1] = { ids = #buy > 0 and buy or farm, need = need, farm = #buy == 0 }
		end
	end
	local out, last = {}, {}
	for _, row in ipairs(list) do
		if row.part then
			row.need = row.need - Bags(row.ids[1]) - (mail[row.ids[1]] or 0)
		end
		if row.need > 0 then
			row.bank, row.alts = 0, 0
			for _, id in ipairs(row.ids) do
				row.bank, row.alts = row.bank + Bank(id), row.alts + OnAlts(id)
			end
			local to = row.farm and last or out
			to[#to + 1] = row
		end
	end
	for _, row in ipairs(last) do
		out[#out + 1] = row
	end
	return out
end

-- Purchases, for when Syndicator isn't there to know them: noted as they're made, added when
-- they go through, and replaced by what the mailbox really holds when it's opened.
local buying, bidding

local function Bought(id, n)
	db.mail[id] = (db.mail[id] or 0) + n
end

local function HookPurchases()
	if not (C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase) then
		return
	end
	hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(id, n)
		buying = { id = tonumber(id), n = tonumber(n) or 1 }
	end)
	hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auction)
		local info = C_AuctionHouse.GetAuctionInfoByID(auction)
		bidding = info and info.itemKey and { auction = auction, id = info.itemKey.itemID }
	end)
end

local function ReadInbox()
	local mail = {}
	for i = 1, GetInboxNumItems() or 0 do
		local _, _, _, _, _, cod = GetInboxHeaderInfo(i)
		if (cod or 0) == 0 then
			for k = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
				local _, id, _, n = GetInboxItem(i, k)
				if id then
					mail[id] = (mail[id] or 0) + (n or 1)
				end
			end
		end
	end
	db.mail = mail
end

--------------------------------------------------------------------------------
-- Reminders, on Upkeep's row if it's there: the first five in your set that are missing or
-- low and can be used now.
--------------------------------------------------------------------------------

local reminded = {} -- Upkeep ids shown now

local function InRaid()
	local _, kind = IsInInstance()
	return kind == "raid"
end

local function SpecialUp()
	for _, s in pairs(SPECIAL) do
		local a = auras and auras[s.aura]
		if a and a.ends > GetTime() then
			return true
		end
	end
	return false
end

-- The item a click should use: the first of the line's you carry that's ready.
local function Usable(line)
	for _, id in ipairs(line.items) do
		if Bags(id) > 0 and not OnCooldown(id) and not (SPECIAL[id] and SpecialUp()) then
			return id
		end
	end
end

function ns.Reminders()
	local out = {}
	for _, line in ipairs(ns.Section("buff")) do
		local state, ends, low = ns.State(line)
		local id = (state == "missing" or state == "low") and Usable(line)
		if id then
			local r = {
				id = "Provisions." .. line.items[1], item = id, icon = ns.Icon(id), order = #out + 1,
				combat = false, glow = false, resting = shared.remind == "always",
				click = { type = "item", item = "item:" .. id },
			}
			if state == "low" then
				r.expires, r.duration = ends, low
			end
			if OnWeapon(id) then
				-- As Bobber's lure and Upkeep's poisons: use it, then pick the weapon.
				local use = "/use item:" .. id .. "\n/use "
				r.click = { type1 = "macro", macrotext1 = use .. 16 }
				if HasWeapon(17) then
					r.click.type2, r.click.macrotext2 = "macro", use .. 17
					r.hint = "Left-click: main hand. Right-click: off hand."
				end
			end
			out[#out + 1] = r
			if #out == MAX_REMINDERS then
				break
			end
		end
	end
	return out
end

local function UpdateReminders()
	if not (type(Upkeep) == "table" and Upkeep.AddReminder and Upkeep.RemoveReminder) then
		return
	end
	local keep = {}
	if (InRaid() or shared.remind == "always") and not UnitIsDeadOrGhost("player") then
		for _, r in ipairs(ns.Reminders()) do
			keep[r.id] = true
			reminded[r.id] = true
			Upkeep.AddReminder(r.id, r)
		end
	end
	for id in pairs(reminded) do
		if not keep[id] then
			reminded[id] = nil
			Upkeep.RemoveReminder(id)
		end
	end
end

--------------------------------------------------------------------------------
-- Driving it
--------------------------------------------------------------------------------

local dirty, since = false, 0

function ns.Refresh()
	dirty = true
end

local function Update()
	if not InCombat() then
		ReadAuras()
		ReadWeapons()
		CheckWatch()
		UpdateReminders()
	end
	if ns.Draw then
		ns.Draw()
	end
end
ns.Update = Update

local events = CreateFrame("Frame")
-- At most every 0.2 seconds after something changed, and otherwise once a second while there's
-- something to show.
events:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if since < 0.2 or not (dirty or since >= 1) then
		return
	end
	local due = dirty or watch or InRaid() or shared.remind == "always" or ns.Showing and ns.Showing()
	since, dirty = 0, false
	if due then
		Update()
	end
end)

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("ITEM_DATA_LOAD_RESULT")
events:RegisterEvent("MAIL_INBOX_UPDATE")
events:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
events:RegisterEvent("AUCTION_HOUSE_PURCHASE_COMPLETED")
events:RegisterUnitEvent("UNIT_AURA", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")

local function Load()
	ProvisionsCharDB = type(ProvisionsCharDB) == "table" and ProvisionsCharDB or {}
	ProvisionsDB = type(ProvisionsDB) == "table" and ProvisionsDB or {}
	db, shared = ProvisionsCharDB, ProvisionsDB
	db.lines, db.mail = db.lines or {}, db.mail or {}
	shared.learned, shared.minimap = shared.learned or {}, shared.minimap or {}
	ns.shared = shared
	HookPurchases()
	if ns.OnLoad then
		ns.OnLoad()
	end
end

events:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
	if event == "ADDON_LOADED" then
		if a1 == ADDON then
			events:UnregisterEvent("ADDON_LOADED")
			Load()
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		Changed()
	elseif event == "ITEM_DATA_LOAD_RESULT" then
		if Find(a1) then
			Changed() -- its use spell may be known now
		else
			ns.Refresh() -- a part's name
		end
	elseif event == "UNIT_SPELLCAST_SENT" then
		-- unit, target, castGUID, spell. Only casts you sent are yours: other players' can
		-- arrive as "player" too. Ones that never land leave an entry behind.
		if a3 and not isSecret(a3) then
			for guid, at in pairs(sent) do
				if GetTime() - at > 30 then
					sent[guid] = nil
				end
			end
			sent[a3] = GetTime()
			if not isSecret(a4) and itemOf[a4] and not InCombat() then
				ReadAuras()
				ReadWeapons()
			end
		end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		-- unit, castGUID, spell
		if not isSecret(a2) and not isSecret(a3) and a3 then
			OnCast(a3, a2 ~= nil and sent[a2] ~= nil)
			ns.Refresh()
		end
	elseif event == "MAIL_INBOX_UPDATE" then
		ReadInbox()
		ns.Refresh()
	elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
		if buying and buying.id then
			Bought(buying.id, buying.n)
		end
		buying = nil
		ns.Refresh()
	elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
		if bidding and bidding.auction == a1 then
			Bought(bidding.id, 1)
			bidding = nil
		end
		ns.Refresh()
	else
		ns.Refresh()
	end
end)
