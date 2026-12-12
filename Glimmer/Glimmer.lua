-- Glimmer: a sparkle on the herb or vein you're near, and sparkles on quest objects.
--
-- Herbs and veins: the game's soft-target interact picks the object the Interact Key would use
-- (the nearest, all around you, within its range) and gives it a nameplate. When that object is
-- a herb you can pick or a vein you can mine (you know Find Herbs or Find Minerals), Glimmer
-- draws the game's own gathering-node sparkle on its nameplate. Only that one node sparkles.
-- Nodes are told apart by name: the herb and ore names GatherReference uses (from GatherMate2),
-- plus any name ending in " Vein" or " Deposit".
--
-- Quest objects: two game settings make quest objects sparkle instead of being outlined
-- (outlineModeShowLootEffectWhenDisabled 1, graphicsOutlineMode 0, and the raid version of the
-- outline setting). The game reads them as it starts, so they take effect after a restart, and
-- with outlines off the hover outline on NPCs and objects is gone too.
--
-- Every setting Glimmer changes is kept in GlimmerDB.saved and put back when that part is
-- turned off. Bobber switches the same soft-target settings while fishing, but only saves and
-- restores those it has to change; with Glimmer's values in place it changes none of them.

local SPARKLE = 984391 -- world/skillactivated/tradeskillnodes/sparkle.blp, the game's node sparkle
local DEFAULT_SIZE = 56
local FIND_HERBS, FIND_MINERALS = 2383, 2580 -- known once you have trained Herbalism, Mining
local KEYBOARD_BIT = 2 -- in softTargetInteract: 1 gamepad, 2 keyboard and mouse, 3 both

local HERBS = {}
for _, name in ipairs({
	"Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn", "Stranglekelp", "Bruiseweed",
	"Wild Steelbloom", "Grave Moss", "Kingsblood", "Liferoot", "Fadeleaf", "Goldthorn", "Khadgar's Whisker",
	"Wintersbite", "Firebloom", "Purple Lotus", "Arthas' Tears", "Sungrass", "Blindweed", "Ghost Mushroom",
	"Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage", "Plaguebloom", "Icecap", "Black Lotus",
	"Demonsage", "Marefoil",
}) do
	HERBS[name] = true
end
local ORES = {}
for _, name in ipairs({
	"Copper Vein", "Tin Vein", "Iron Deposit", "Silver Vein", "Gold Vein", "Mithril Deposit",
	"Ooze Covered Mithril Deposit", "Truesilver Deposit", "Ooze Covered Silver Vein", "Ooze Covered Gold Vein",
	"Ooze Covered Truesilver Deposit", "Ooze Covered Rich Thorium Vein", "Ooze Covered Thorium Vein",
	"Small Thorium Vein", "Rich Thorium Vein", "Dark Iron Deposit", "Lesser Bloodstone Deposit",
	"Incendicite Mineral Vein", "Large Obsidian Chunk", "Small Obsidian Chunk", "Heavy Thorium Vein",
}) do
	ORES[name] = true
end

-- Per part: setting name -> function(current value) returning the value to switch to, or nil
-- if the current one will do.
local PARTS = {
	nodes = {
		-- The node sparkle needs the soft-target pick (from the keyboard), far and all around,
		-- and the nameplate the game gives a picked object. Bobber's values exactly.
		softTargetInteract = function(value)
			local n = tonumber(value) or 0
			if n % 4 < KEYBOARD_BIT then
				return tostring(n - n % 4 + 3)
			end
		end,
		SoftTargetInteractArc = function(value)
			if (tonumber(value) or 0) < 2 then
				return "2"
			end
		end,
		SoftTargetInteractRange = function(value)
			if (tonumber(value) or 0) < 30 then
				return "30"
			end
		end,
		SoftTargetIconGameObject = function(value)
			if value ~= "1" then
				return "1"
			end
		end,
	},
	quests = {
		outlineModeShowLootEffectWhenDisabled = function(value)
			if value ~= "1" then
				return "1"
			end
		end,
		graphicsOutlineMode = function(value)
			if value ~= "0" then
				return "0"
			end
		end,
		raidGraphicsOutlineMode = function(value)
			if value ~= "0" then
				return "0"
			end
		end,
	},
}

local db -- GlimmerDB: { nodes, quests, size, saved = { setting name -> value to put back } }

local function Print(text)
	print("|cff33ff99Glimmer:|r " .. text)
end

local function IsHidden(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

local function Try(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b = pcall(fn, ...)
	if ok and not IsHidden(a) then
		return a, b
	end
end

---------------------------------------------------------------------------------------------
-- Settings

-- Switches a part's settings on, keeping the originals the first time each changes.
local function SwitchOn(part)
	for name, wanted in pairs(PARTS[part]) do
		local current = GetCVar(name)
		local value = current and wanted(current)
		if value then
			if db.saved[name] == nil then
				db.saved[name] = current
			end
			SetCVar(name, value)
		end
	end
end

local function PutBack(part)
	for name in pairs(PARTS[part]) do
		if db.saved[name] ~= nil then
			SetCVar(name, db.saved[name])
			db.saved[name] = nil
		end
	end
end

---------------------------------------------------------------------------------------------
-- The sparkle

local sparkle = CreateFrame("Frame", nil, UIParent)
sparkle:SetFrameStrata("BACKGROUND")
sparkle:Hide()
local art = sparkle:CreateTexture(nil, "ARTWORK")
art:SetTexture(SPARKLE)
art:SetBlendMode("ADD")
art:SetAllPoints()
local spin = art:CreateAnimationGroup()
spin:SetLooping("REPEAT")
local turn = spin:CreateAnimation("Rotation")
turn:SetDegrees(-360)
turn:SetDuration(8)
local pulse = art:CreateAnimationGroup()
pulse:SetLooping("BOUNCE")
local fade = pulse:CreateAnimation("Alpha")
fade:SetFromAlpha(0.45)
fade:SetToAlpha(1)
fade:SetDuration(0.8)

-- "herb" or "ore" for a gathering node's name, nil for anything else.
local function NodeKind(name)
	if HERBS[name] then
		return "herb"
	end
	if ORES[name] or name:find(" Vein$") or name:find(" Deposit$") then
		return "ore"
	end
end

local function CanGather(kind)
	if kind == "herb" then
		return IsPlayerSpell(FIND_HERBS)
	elseif kind == "ore" then
		return IsPlayerSpell(FIND_MINERALS)
	end
	return false
end

-- The nameplate of the soft-interact target, or nil when it has none an addon may use.
local function SoftPlate()
	local plate = Try(C_NamePlate.GetNamePlateForUnit, "softinteract")
	if plate then
		return plate
	end
	for _, p in ipairs(Try(C_NamePlate.GetNamePlates) or {}) do
		local token = p.namePlateUnitToken
		if type(token) == "string" and Try(UnitIsUnit, token, "softinteract") then
			return p
		end
	end
end

local activeTokens = {} -- nameplate unit tokens from NAME_PLATE_UNIT_ADDED, until removed

-- What the sparkle would go on: name, kind, can gather, plate. For the update and /glimmer debug.
local function Look()
	-- The soft-interact unit, when the game exposes it.
	if Try(UnitExists, "softinteract") then
		local name = Try(UnitName, "softinteract")
		if type(name) == "string" then
			local kind = NodeKind(name)
			return name, kind, kind ~= nil and CanGather(kind), SoftPlate()
		end
	end
	-- Otherwise a nameplate whose name is a node's: an object gets one only while it's picked.
	for token in pairs(activeTokens) do
		local name = Try(UnitName, token)
		local kind = type(name) == "string" and NodeKind(name)
		if kind then
			return name, kind, CanGather(kind), Try(C_NamePlate.GetNamePlateForUnit, token)
		end
	end
end

---------------------------------------------------------------------------------------------
-- /glimmer trace: what the game reports as the pick changes and plates come and go, to chat
-- and to GlimmerDB.trace (saved on /reload).

local tracing = false
local TRACE_LINES = 200

local function Readable(value)
	if IsHidden(value) then
		return "<hidden>"
	end
	return tostring(value)
end

local function PlateCounts()
	local shown = Try(C_NamePlate.GetNamePlates)
	local all = Try(C_NamePlate.GetNamePlates, true)
	return type(shown) == "table" and #shown or -1, type(all) == "table" and #all or -1
end

local function Trace(text)
	if not tracing then
		return
	end
	print("|cff33ff99Glimmer trace:|r " .. text)
	table.insert(db.trace, date("%H:%M:%S") .. " " .. text)
	if #db.trace > TRACE_LINES then
		table.remove(db.trace, 1)
	end
end

local function Hide()
	if sparkle:IsShown() then
		spin:Stop()
		pulse:Stop()
		sparkle:Hide()
	end
end

local currentPlate
local testUntil = 0 -- GetTime() a /glimmer test ends
local function Update()
	if GetTime() < testUntil then
		return
	end
	if not (db and db.nodes) then
		Hide()
		return
	end
	local _, kind, gather, plate = Look()
	if not (kind and gather and plate) then
		currentPlate = nil
		Hide()
		return
	end
	if plate ~= currentPlate or not sparkle:IsShown() then
		currentPlate = plate
		local size = db.size or DEFAULT_SIZE
		sparkle:SetSize(size, size)
		sparkle:ClearAllPoints()
		sparkle:SetPoint("CENTER", plate, "CENTER", 0, 0)
		sparkle:Show()
		spin:Play()
		pulse:Play()
	end
end

---------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
local since = 0
events:SetScript("OnUpdate", function(_, elapsed)
	-- The plate can come a moment after the pick changes, and go without an event.
	since = since + elapsed
	if since >= 0.2 then
		since = 0
		Update()
	end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_SOFT_INTERACT_CHANGED", "NAME_PLATE_UNIT_ADDED",
	"NAME_PLATE_UNIT_REMOVED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg, arg2)
	if event == "NAME_PLATE_UNIT_ADDED" and type(arg) == "string" and not IsHidden(arg) then
		activeTokens[arg] = true
		Trace(("plate added: %s, name %s, guid %s, plate %s, is softinteract %s"):format(arg,
			Readable(Try(UnitName, arg)), Readable(Try(UnitGUID, arg)), tostring(Try(C_NamePlate.GetNamePlateForUnit, arg) ~= nil),
			tostring(Try(UnitIsUnit, arg, "softinteract"))))
	elseif event == "NAME_PLATE_UNIT_REMOVED" and type(arg) == "string" and not IsHidden(arg) then
		activeTokens[arg] = nil
		Trace("plate removed: " .. arg)
	elseif event == "PLAYER_SOFT_INTERACT_CHANGED" then
		local shown, all = PlateCounts()
		Trace(("pick changed: %s -> %s; softinteract exists %s, name %s; plates %d, with forbidden %d"):format(Readable(arg),
			Readable(arg2), tostring(Try(UnitExists, "softinteract")), Readable(Try(UnitName, "softinteract")), shown, all))
	end
	if event == "ADDON_LOADED" then
		if arg == "Glimmer" then
			GlimmerDB = GlimmerDB or {}
			db = GlimmerDB
			db.saved = db.saved or {}
			if db.nodes == nil then
				db.nodes = true
			end
			if db.quests == nil then
				db.quests = true
			end
		end
		return
	end
	if not db then
		return
	end
	if event == "PLAYER_LOGIN" then
		-- Again at every login: a graphics preset can switch the outline mode back.
		for part in pairs(PARTS) do
			if db[part] then
				SwitchOn(part)
			end
		end
	end
	Update()
end)

---------------------------------------------------------------------------------------------

local function OnOff(value)
	return value and "on" or "off"
end

SLASH_GLIMMER1 = "/glimmer"
SlashCmdList.GLIMMER = function(message)
	if not db then
		return
	end
	local command, arg = (message or ""):lower():match("^%s*(%S*)%s*(%S*)")
	if command == "nodes" or command == "quests" then
		local on = arg == "on" or (arg ~= "off" and not db[command])
		db[command] = on
		if on then
			SwitchOn(command)
		else
			PutBack(command)
		end
		Update()
		Print(("%s %s.%s"):format(command == "nodes" and "herb and vein sparkle" or "quest object sparkles", OnOff(on),
			command == "quests" and " The game picks this up after a restart." or ""))
	elseif command == "size" and tonumber(arg) then
		db.size = math.max(16, math.min(200, tonumber(arg)))
		currentPlate = nil
		Update()
		Print("sparkle size " .. db.size)
	elseif command == "trace" then
		tracing = not tracing
		if tracing then
			db.trace = {}
			Print("trace on: walk up to a herb or vein until its icon shows, then away. /glimmer trace again stops it; "
				.. "/reload saves the lines.")
			local shown, all = PlateCounts()
			Trace(("start: SoftTargetNameplateInteract=%s, softinteract exists %s, plates %d, with forbidden %d"):format(
				tostring(GetCVar("SoftTargetNameplateInteract")), tostring(Try(UnitExists, "softinteract")), shown, all))
		else
			Print(("trace off, %d lines kept; /reload saves them"):format(#db.trace))
		end
	elseif command == "test" then
		-- The sparkle in the middle of the screen for 5 seconds, to see the texture itself.
		currentPlate = "test"
		local size = db.size or DEFAULT_SIZE
		sparkle:SetSize(size, size)
		sparkle:ClearAllPoints()
		sparkle:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		sparkle:Show()
		spin:Play()
		pulse:Play()
		testUntil = GetTime() + 5
		Print("the sparkle is in the middle of the screen for 5 seconds")
	elseif command == "debug" then
		local name, kind, gather, plate = Look()
		Print(("soft-interact target: %s, node: %s, can gather: %s, nameplate: %s"):format(tostring(name), tostring(kind),
			tostring(gather), plate and "yes" or "no"))
		-- Each step on its own, to see which one fails.
		Print(("softinteract: UnitExists %s, UnitName %s, UnitGUID %s"):format(tostring(Try(UnitExists, "softinteract")),
			tostring(Try(UnitName, "softinteract")), tostring(Try(UnitGUID, "softinteract"))))
		Print(("Find Herbs 2383: IsPlayerSpell %s, IsSpellKnown %s; Find Minerals 2580: IsPlayerSpell %s, IsSpellKnown %s")
			:format(tostring(Try(IsPlayerSpell, FIND_HERBS)), tostring(Try(IsSpellKnown, FIND_HERBS)),
			tostring(Try(IsPlayerSpell, FIND_MINERALS)), tostring(Try(IsSpellKnown, FIND_MINERALS))))
		Print(("GetNamePlateForUnit(\"softinteract\"): %s"):format(tostring(Try(C_NamePlate.GetNamePlateForUnit,
			"softinteract") ~= nil)))
		local list = Try(C_NamePlate.GetNamePlates) or {}
		Print(("GetNamePlates: %d plates"):format(#list))
		for i, p in ipairs(list) do
			local token = p.namePlateUnitToken
			print(("  %d: token %s, softinteract %s, name %s"):format(i, tostring(token),
				tostring(Try(UnitIsUnit, token, "softinteract")), tostring(Try(UnitName, token))))
		end
		local all = Try(C_NamePlate.GetNamePlates, true)
		if type(all) == "table" and #all ~= #list then
			Print(("with forbidden plates: %d"):format(#all))
		end
		for part, settings in pairs(PARTS) do
			local values = {}
			for setting in pairs(settings) do
				values[#values + 1] = ("%s=%s"):format(setting, tostring(GetCVar(setting)))
			end
			table.sort(values)
			Print(("%s (%s): %s"):format(part, OnOff(db[part]), table.concat(values, ", ")))
		end
	else
		Print(("herb and vein sparkle %s, quest object sparkles %s, size %d"):format(OnOff(db.nodes), OnOff(db.quests),
			db.size or DEFAULT_SIZE))
		Print("/glimmer nodes on|off, /glimmer quests on|off, /glimmer size <pixels>, /glimmer debug")
	end
end
