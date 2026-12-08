-- ZeppelinSigns: the destination over each zeppelin master, so you can see at a glance which
-- zeppelin goes where.
--
-- An addon can only draw over an NPC through its nameplate, and friendly NPCs have none unless
-- the "Friendly NPCs" nameplate option is on. ZeppelinSigns turns that option on while you're
-- within 30 yards of a zeppelin master and puts your own setting back when you move away, so
-- nameplates elsewhere stay as you have them. The masters stand at the landing of their own
-- zeppelin; each one's nameplate gets a sign with where that zeppelin goes.

local MASTERS = {
	-- NPC id -> name, destination, and where they stand on Forever's zone maps (Classic map ids,
	-- positions from Wowhead). Two at each tower.
	[9564] = { name = "Frezza", to = "Undercity", map = 1411, x = 0.508, y = 0.135 }, -- Durotar, by Orgrimmar
	[12136] = { name = "Snurk Bucksquick", to = "Grom'gol", map = 1411, x = 0.506, y = 0.128 },
	[9566] = { name = "Zapetta", to = "Orgrimmar", map = 1420, x = 0.608, y = 0.588 }, -- Tirisfal, by Undercity
	[3150] = { name = "Hin Denburg", to = "Grom'gol", map = 1420, x = 0.618, y = 0.590 },
	[3149] = { name = "Nez'raz", to = "Orgrimmar", map = 1434, x = 0.314, y = 0.298 }, -- Grom'gol, Stranglethorn
	[12137] = { name = "Squibby Overspeck", to = "Undercity", map = 1434, x = 0.315, y = 0.294 },
}
local BY_NAME = {}
for id, master in pairs(MASTERS) do
	BY_NAME[master.name] = id
end

local NEAR, FAR = 30, 35 -- yards from a master: the option goes on within NEAR, back beyond FAR
local SETTING = "nameplateShowFriendlyNpcs"
local SIGN_GAP = 4 -- pixels between the top of the nameplate and the sign

local db -- ZeppelinSignsDB: { saved = the option's value to put back, while it's switched on }

local function Print(text)
	print("|cff33ff99ZeppelinSigns:|r " .. text)
end

local function IsHidden(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

local function Try(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b = pcall(fn, ...)
	if ok and not IsHidden(a) and not IsHidden(b) then
		return a, b
	end
end

---------------------------------------------------------------------------------------------
-- The friendly NPC nameplate option, on near the masters

-- Where you are on a map, in yards from its top left; nil off that map.
local function YardsOn(map)
	local pos = Try(C_Map.GetPlayerMapPosition, map, "player")
	local width, height = Try(C_Map.GetMapWorldSize, map)
	local x, y = pos and pos.x, pos and pos.y
	if type(x) == "number" and type(y) == "number" and not IsHidden(x) and not IsHidden(y)
		and type(width) == "number" and type(height) == "number" then
		return x * width, y * height, width, height
	end
end

-- Yards to the nearest zeppelin master and their NPC id, or nil when you're on none of their maps.
local function MasterDistance()
	local best, which
	local seen = {} -- map -> { x, y, width, height } or false
	for id, master in pairs(MASTERS) do
		local here = seen[master.map]
		if here == nil then
			local x, y, width, height = YardsOn(master.map)
			here = x and { x, y, width, height } or false
			seen[master.map] = here
		end
		if here then
			local dx, dy = here[1] - master.x * here[3], here[2] - master.y * here[4]
			local distance = math.sqrt(dx * dx + dy * dy)
			if not best or distance < best then
				best, which = distance, id
			end
		end
	end
	return best, which
end

local near = false -- within NEAR yards of a master, and since then not beyond FAR
local onHere = false -- the option was seen to for this stay

local function UpdateSetting()
	local distance = MasterDistance()
	near = distance ~= nil and (distance <= NEAR or (near and distance <= FAR))
	if InCombatLockdown() then
		return
	end
	if near then
		-- Once per stay, so turning the option off by hand there sticks.
		if not onHere then
			onHere = true
			local current = GetCVar(SETTING)
			if current ~= nil and current ~= "1" then
				if db.saved == nil then
					db.saved = current
				end
				pcall(SetCVar, SETTING, "1")
			end
		end
	else
		onHere = false
		if db.saved ~= nil then
			pcall(SetCVar, SETTING, db.saved)
			db.saved = nil
		end
	end
end

---------------------------------------------------------------------------------------------
-- Signs

-- The zeppelin master a nameplate belongs to (NPC id), by the id in its GUID or else its name.
local function MasterOf(unit)
	local guid = Try(UnitGUID, unit)
	local id = type(guid) == "string" and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
	if id and MASTERS[id] then
		return id
	end
	local name = Try(UnitName, unit)
	return type(name) == "string" and BY_NAME[name] or nil
end

local signs = {} -- nameplate unit token -> its sign
local spare = {}

local function NewSign()
	local sign = CreateFrame("Frame")
	sign:SetSize(1, 1)
	sign.text = sign:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	sign.text:SetPoint("BOTTOM")
	return sign
end

local function Release(unit)
	local sign = signs[unit]
	if sign then
		signs[unit] = nil
		sign:Hide()
		sign:ClearAllPoints()
		sign:SetParent(nil)
		spare[#spare + 1] = sign
	end
end

local function Attach(unit)
	Release(unit)
	local id = MasterOf(unit)
	local plate = id and Try(C_NamePlate.GetNamePlateForUnit, unit)
	if not plate then
		return
	end
	local sign = table.remove(spare) or NewSign()
	sign:SetParent(plate)
	sign:ClearAllPoints()
	sign:SetPoint("BOTTOM", plate, "TOP", 0, SIGN_GAP)
	sign.text:SetText(MASTERS[id].to)
	sign:Show()
	signs[unit] = sign
end

-- Plates there before the addon heard of them (a /reload at a tower).
local function AttachAll()
	for _, plate in ipairs(Try(C_NamePlate.GetNamePlates) or {}) do
		local unit = plate.namePlateUnitToken
		if type(unit) == "string" and not IsHidden(unit) and not signs[unit] then
			Attach(unit)
		end
	end
end

---------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
local since = 0
events:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if since >= 1 and db then
		since = 0
		UpdateSetting()
	end
end)
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "NAME_PLATE_UNIT_ADDED",
	"NAME_PLATE_UNIT_REMOVED" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg)
	if event == "ADDON_LOADED" then
		if arg == "ZeppelinSigns" then
			ZeppelinSignsDB = ZeppelinSignsDB or {}
			db = ZeppelinSignsDB
		end
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		if type(arg) == "string" and not IsHidden(arg) then
			Attach(arg)
		end
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		if type(arg) == "string" and not IsHidden(arg) then
			Release(arg)
		end
	elseif db then
		if event == "PLAYER_ENTERING_WORLD" then
			AttachAll()
		end
		UpdateSetting()
	end
end)

---------------------------------------------------------------------------------------------

-- /zsigns: what the addon sees, to chat.
SLASH_ZEPPELINSIGNS1 = "/zsigns"
SlashCmdList.ZEPPELINSIGNS = function()
	if not db then
		return
	end
	local distance, id = MasterDistance()
	Print(("nearest master: %s, %s yards; near: %s; %s = %s, to put back: %s"):format(
		id and MASTERS[id].name or "none on this map", distance and ("%d"):format(distance) or "?", tostring(near),
		SETTING, tostring(GetCVar(SETTING)), tostring(db.saved)))
	local plates = Try(C_NamePlate.GetNamePlates) or {}
	Print(("%d nameplates"):format(#plates))
	for i, plate in ipairs(plates) do
		local unit = plate.namePlateUnitToken
		local master = type(unit) == "string" and MasterOf(unit)
		local guid = type(unit) == "string" and Try(UnitGUID, unit)
		print(("  %d: %s, name %s, guid %s, sign %s"):format(i, tostring(unit),
			tostring(type(unit) == "string" and Try(UnitName, unit)), guid == nil and "<hidden>" or tostring(guid),
			master and (signs[unit] and MASTERS[master].to or "missing") or "no"))
	end
end
