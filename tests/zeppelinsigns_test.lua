-- ZeppelinSigns mock: the friendly NPC nameplate option on within 30 yards of a zeppelin master
-- and put back after, and the destination sign on the masters' nameplates. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local frames = {}
local function NewFrame(kind)
  local f = { kind = kind, scripts = {}, events = {}, shown = true }
  setmetatable(f, { __index = function(_, method)
    if method == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "RegisterEvent" then return function(self, e) self.events[e] = true end end
    if method == "Show" then return function(self) self.shown = true end end
    if method == "Hide" then return function(self) self.shown = false end end
    if method == "IsShown" then return function(self) return self.shown end end
    if method == "SetParent" then return function(self, p) self.parent = p end end
    if method == "SetPoint" then return function(self, _, rel) self.anchor = rel end end
    if method == "ClearAllPoints" then return function(self) self.anchor = nil end end
    if method == "SetText" then return function(self, t) self.text = t end end
    if method == "CreateFontString" then return function() return NewFrame("FontString") end end
    return function() end
  end })
  frames[#frames + 1] = f
  return f
end

local SIZES = { [1411] = { 5287.5, 3525 }, [1420] = { 4518.75, 3012.5 }, [1434] = { 6381.25, 4254.17 } } -- yards
local cvars = { nameplateShowFriendlyNpcs = "1" }
local pos = { map = 1411, x = 0.2, y = 0.5 } -- far from the Durotar tower
local combat = false
local units = {} -- nameplate token -> { name, guid, plate }
local hiddenGuids = false

local env = setmetatable({
  CreateFrame = function(kind) return NewFrame(kind) end,
  GetCVar = function(name) return cvars[name] end,
  SetCVar = function(name, value) cvars[name] = tostring(value) end,
  InCombatLockdown = function() return combat end,
  C_Map = {
    GetPlayerMapPosition = function(map) if map == pos.map then return { x = pos.x, y = pos.y } end end,
    GetMapWorldSize = function(map) local s = SIZES[map] or { 4000, 3000 }; return s[1], s[2] end,
  },
  C_NamePlate = {
    GetNamePlateForUnit = function(unit) return units[unit] and units[unit].plate end,
    GetNamePlates = function()
      local list = {}
      for token, u in pairs(units) do u.plate.namePlateUnitToken = token; list[#list + 1] = u.plate end
      return list
    end,
  },
  UnitName = function(unit) return units[unit] and units[unit].name end,
  UnitGUID = function(unit) return units[unit] and units[unit].guid end,
  issecretvalue = function(v) return hiddenGuids and type(v) == "string" and v:find("^Creature") ~= nil end,
  print = function() end,
  SlashCmdList = {},
  -- Logged out by a master last time: the option is still on, and the original waits to go back.
  ZeppelinSignsDB = { saved = "0" },
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })

local chunk = assert(loadfile(path, "t", env))
chunk("ZeppelinSigns")

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick()
  for _, f in ipairs(frames) do
    if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end
  end
end
-- Stand this many yards east of a spot on a map (Frezza's, in Durotar, unless given).
local function MoveTo(yards, map, x, y)
  map, x, y = map or 1411, x or 0.508, y or 0.135
  pos.map, pos.x, pos.y = map, x + yards / SIZES[map][1], y
  Tick()
end

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (": " .. tostring(detail))))
end
local function On() return cvars.nameplateShowFriendlyNpcs == "1" end
local function Plate(token, name, id)
  local plate = NewFrame("Plate")
  units[token] = { name = name, guid = id and ("Creature-0-5250-1-123-%d-0000ABCDEF"):format(id), plate = plate }
  Fire("NAME_PLATE_UNIT_ADDED", token)
  return plate
end
local function SignOn(plate)
  for _, f in ipairs(frames) do
    if f.kind == "Frame" and f.parent == plate and f.shown then return f end
  end
end
local function SignText(plate)
  local sign = SignOn(plate)
  return sign and sign.text and sign.text.text
end

Fire("ADDON_LOADED", "ZeppelinSigns")
Fire("PLAYER_ENTERING_WORLD")
Check("logged out by a master: away from them the option goes back", not On() and env.ZeppelinSignsDB.saved == nil)

MoveTo(100)
Check("100 yards from Frezza: off", not On())
MoveTo(40)
Check("40 yards: still off", not On())
MoveTo(25)
Check("25 yards: on, the original kept", On() and env.ZeppelinSignsDB.saved == "0")

-- Plates come for the NPCs nearby.
local frezza = Plate("nameplate1", "Frezza", 9564)
local grunt = Plate("nameplate2", "Orgrimmar Grunt", 3296)
Check("Frezza's sign says Undercity", SignText(frezza) == "Undercity", SignText(frezza))
Check("and sits on top of his nameplate", SignOn(frezza).anchor == frezza)
Check("a grunt gets no sign", SignOn(grunt) == nil)
hiddenGuids = true
local snurk = Plate("nameplate3", "Snurk Bucksquick", 12136)
Check("GUID hidden: found by name, Grom'gol", SignText(snurk) == "Grom'gol", SignText(snurk))
hiddenGuids = false
local renamed = Plate("nameplate4", "Someone Else", 3149)
Check("found by NPC id whatever the name: Orgrimmar", SignText(renamed) == "Orgrimmar", SignText(renamed))

Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
units.nameplate1 = nil
Check("plate gone: sign hidden", SignOn(frezza) == nil)
local signs = 0
for _, f in ipairs(frames) do if f.kind == "Frame" and f.text then signs = signs + 1 end end
local squibby = Plate("nameplate1", "Squibby Overspeck", 12137)
local after = 0
for _, f in ipairs(frames) do if f.kind == "Frame" and f.text then after = after + 1 end end
Check("the freed sign is reused", after == signs and SignText(squibby) == "Undercity", after - signs)
units.nameplate1 = { name = "Orgrimmar Grunt", guid = "Creature-0-1-1-1-3296-0", plate = squibby }
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
Check("a token reused for someone else loses the sign", SignOn(squibby) == nil)

-- Leaving.
MoveTo(33)
Check("33 yards on the way out: still on", On())
combat = true
MoveTo(60)
Check("left in combat: put back only after it", On())
combat = false
Fire("PLAYER_REGEN_ENABLED")
Check("combat over: back to off", not On() and env.ZeppelinSignsDB.saved == nil)
MoveTo(33)
Check("33 yards on the way in: not yet", not On())

-- Each master counts on their own: at the Undercity tower they stand about 45 yards apart.
MoveTo(20, 1420, 0.618, 0.590) -- east of him, away from Zapetta
Check("20 yards from Hin Denburg, over 60 from Zapetta: on", On())
MoveTo(200, 1420, 0.618, 0.590)
Check("and off away from both", not On())

-- Turned off by hand there: stays off for that stay.
MoveTo(10)
Check("back by Frezza: on", On())
cvars.nameplateShowFriendlyNpcs = "0"
MoveTo(5)
Check("turned off by hand there: left off", not On())
MoveTo(100)
MoveTo(10)
Check("next visit: on again", On())
MoveTo(100)

-- Someone who keeps friendly NPC plates on: nothing to change, nothing put back.
cvars.nameplateShowFriendlyNpcs = "1"
MoveTo(10)
Check("already on: nothing kept", env.ZeppelinSignsDB.saved == nil)
MoveTo(100)
Check("and left on after", On())

-- Another continent: no master on this map.
pos.map = 1453
Tick()
Check("no master on this map: nothing changes", On())

-- A /reload by a master: plates already there get their signs.
for token in pairs(units) do units[token] = nil end
local zapetta = NewFrame("Plate")
units.nameplate9 = { name = "Zapetta", guid = "Creature-0-1-1-1-9566-0", plate = zapetta }
Fire("PLAYER_ENTERING_WORLD")
Check("plates already there get signs at login", SignText(zapetta) == "Orgrimmar", SignText(zapetta))

env.SlashCmdList.ZEPPELINSIGNS("")
print(failed and "FAILED" or "ok")
