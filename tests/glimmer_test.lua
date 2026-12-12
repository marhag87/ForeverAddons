-- Glimmer mock: the settings it switches on and puts back, and the sparkle on the soft-interact
-- target's nameplate for herbs and veins you can gather. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local frames = {}
local function NewFrame(kind)
  local f = { kind = kind, scripts = {}, events = {}, shown = true, points = {} }
  setmetatable(f, { __index = function(_, method)
    if method == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "RegisterEvent" then return function(self, e) self.events[e] = true end end
    if method == "Show" then return function(self) self.shown = true end end
    if method == "Hide" then return function(self) self.shown = false end end
    if method == "IsShown" then return function(self) return self.shown end end
    if method == "SetPoint" then return function(self, _, rel) self.points[#self.points + 1] = rel end end
    if method == "ClearAllPoints" then return function(self) self.points = {} end end
    if method == "SetSize" then return function(self, w) self.size = w end end
    if method == "CreateTexture" then return function() return NewFrame("Texture") end end
    if method == "CreateAnimationGroup" then
      return function()
        local g = { playing = false }
        function g.Play(self) self.playing = true end
        function g.Stop(self) self.playing = false end
        function g.SetLooping() end
        function g.CreateAnimation() return M end
        return g
      end
    end
    return function() end
  end })
  frames[#frames + 1] = f
  return f
end

local cvars = {
  softTargetInteract = "1", SoftTargetInteractArc = "0", SoftTargetInteractRange = "10", SoftTargetIconGameObject = "0",
  outlineModeShowLootEffectWhenDisabled = "0", graphicsOutlineMode = "2", raidGraphicsOutlineMode = "1",
}
local original = {}
for k, v in pairs(cvars) do original[k] = v end
local known = {} -- spell ids the player knows
local soft -- { name, plate = frame or nil, listed = frame or nil } for the soft-interact target
local plates = {} -- what C_NamePlate.GetNamePlates lists
local tokenNames, tokenPlates = {}, {} -- nameplate token -> name, plate

local clock = 100
local env = setmetatable({
  CreateFrame = function(kind) return NewFrame(kind) end,
  GetTime = function() return clock end,
  UIParent = {},
  GetCVar = function(name) return cvars[name] end,
  SetCVar = function(name, value) cvars[name] = tostring(value) end,
  IsPlayerSpell = function(id) return known[id] == true end,
  UnitExists = function(unit) return unit == "softinteract" and soft ~= nil end,
  UnitName = function(unit)
    if unit == "softinteract" then return soft and soft.name or nil end
    return tokenNames[unit]
  end,
  UnitGUID = function() return nil end,
  date = function() return "12:00:00" end,
  UnitIsUnit = function(a, b) return a == b or (b == "softinteract" and soft and soft.token == a) or false end,
  C_NamePlate = {
    GetNamePlateForUnit = function(unit)
      if unit == "softinteract" then return soft and soft.plate or nil end
      return tokenPlates[unit]
    end,
    GetNamePlates = function() return plates end,
  },
  issecretvalue = function() return false end,
  print = function() end,
  SlashCmdList = {},
  GlimmerDB = false,
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })

local chunk = assert(loadfile(path, "t", env))
chunk("Glimmer")

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick()
  for _, f in ipairs(frames) do
    if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 0.25) end
  end
end

local sparkle = frames[1] -- the first frame Glimmer makes
local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (": " .. tostring(detail))))
end
local function Sparkling() return sparkle.shown end
local function Target(name, withPlate)
  local plate = withPlate and NewFrame("Plate") or nil
  soft = name and { name = name, plate = plate } or nil
  Fire("PLAYER_SOFT_INTERACT_CHANGED")
  Tick()
  return plate
end

Fire("ADDON_LOADED", "Glimmer")
Fire("PLAYER_LOGIN")
Check("soft-target settings on", cvars.softTargetInteract == "3" and cvars.SoftTargetInteractArc == "2"
  and cvars.SoftTargetInteractRange == "30" and cvars.SoftTargetIconGameObject == "1")
Check("quest sparkle settings on", cvars.outlineModeShowLootEffectWhenDisabled == "1" and cvars.graphicsOutlineMode == "0"
  and cvars.raidGraphicsOutlineMode == "0")
-- Bobber's rules: with these values it has nothing to change, so nothing to put back after fishing.
local n = tonumber(cvars.softTargetInteract)
Check("Bobber would find nothing to change", n % 4 >= 2 and tonumber(cvars.SoftTargetInteractArc) >= 2
  and tonumber(cvars.SoftTargetInteractRange) >= 30 and cvars.SoftTargetIconGameObject == "1")

-- Herbs and veins.
known[2383] = true -- Find Herbs: Herbalism
local plate = Target("Peacebloom", true)
Check("a herb you can pick sparkles", Sparkling() and sparkle.points[1] == plate)
Target("Mailbox", true)
Check("a mailbox doesn't", not Sparkling())
Target("Copper Vein", true)
Check("a vein without Mining doesn't", not Sparkling())
known[2580] = true -- Find Minerals: Mining
Target("Copper Vein", true)
Check("with Mining it does", Sparkling())
Target("Indurium Mineral Vein", true)
Check("a vein not on the list still counts by its name", Sparkling())
Target("Large Obsidian Chunk", true)
Check("ore without the Vein or Deposit ending counts from the list", Sparkling())
Target("Demonsage", true)
Check("a herb added with the 2026-12 data sparkles", Sparkling())
known[2383] = nil
Target("Peacebloom", true)
Check("a herb without Herbalism doesn't", not Sparkling())
known[2383] = true
Target("Silverleaf", false)
Check("no nameplate an addon may use: nothing", not Sparkling())
local listed = NewFrame("Plate")
listed.namePlateUnitToken = "nameplate3"
plates = { NewFrame("Plate"), listed }
soft = { name = "Silverleaf", token = "nameplate3" }
Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
Tick()
Check("found through the plate list when asking by token fails", Sparkling() and sparkle.points[1] == listed)
plates = {}
Target(nil)
Check("no target: nothing", not Sparkling())

-- No "softinteract" unit at all (as the first try in game suggested), but a plate added for the
-- herb: found by the plate's name.
local herbPlate = NewFrame("Plate")
tokenNames.nameplate7, tokenPlates.nameplate7 = "Peacebloom", herbPlate
Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
Tick()
Check("a plate added for a herb sparkles without the softinteract unit", Sparkling() and sparkle.points[1] == herbPlate)
tokenNames.nameplate8, tokenPlates.nameplate8 = "Thrall", NewFrame("Plate")
Fire("NAME_PLATE_UNIT_ADDED", "nameplate8")
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
Tick()
Check("its plate removed, and a player's plate doesn't count: nothing", not Sparkling())
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate8")

-- /glimmer trace logs plates and pick changes, kept in GlimmerDB.trace.
env.SlashCmdList.GLIMMER("trace")
Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
Fire("PLAYER_SOFT_INTERACT_CHANGED", "GameObject-old", "GameObject-new")
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
env.SlashCmdList.GLIMMER("trace")
local log = table.concat(env.GlimmerDB.trace, "\n")
Check("the trace has the plate and the pick change", log:find("plate added: nameplate7, name Peacebloom", 1, true)
  and log:find("pick changed: GameObject-old -> GameObject-new", 1, true) and log:find("plate removed: nameplate7", 1, true), log)
Fire("NAME_PLATE_UNIT_ADDED", "nameplate7")
Check("trace off: nothing more logged", #env.GlimmerDB.trace == select(2, log:gsub("\n", "")) + 1)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7")
Tick()

-- /glimmer size, nodes off and on, quests off.
env.SlashCmdList.GLIMMER("size 80")
plate = Target("Peacebloom", true)
Check("/glimmer size sets the sparkle's size", sparkle.size == 80)
env.SlashCmdList.GLIMMER("nodes off")
Tick()
Check("nodes off: no sparkle", not Sparkling())
Check("and the soft-target settings are back", cvars.softTargetInteract == original.softTargetInteract
  and cvars.SoftTargetInteractRange == original.SoftTargetInteractRange and env.GlimmerDB.saved.softTargetInteract == nil)
env.SlashCmdList.GLIMMER("nodes on")
Tick()
Check("nodes on again", Sparkling() and cvars.softTargetInteract == "3")
env.SlashCmdList.GLIMMER("quests off")
Check("quests off: the outline settings are back", cvars.graphicsOutlineMode == "2" and cvars.raidGraphicsOutlineMode == "1"
  and cvars.outlineModeShowLootEffectWhenDisabled == "0")
Check("nodes unaffected", cvars.softTargetInteract == "3")

-- A graphics preset turns outlines back on: the next login switches them off again, and the
-- original kept is still the first one.
env.SlashCmdList.GLIMMER("quests on")
cvars.graphicsOutlineMode = "1"
Fire("PLAYER_LOGIN")
Check("next login switches outlines off again", cvars.graphicsOutlineMode == "0")
Check("the original kept is the first one", env.GlimmerDB.saved.graphicsOutlineMode == "2")
-- /glimmer test: the sparkle in the middle of the screen for 5 seconds, whatever is targeted.
Target(nil)
env.SlashCmdList.GLIMMER("test")
Tick()
Check("/glimmer test shows the sparkle on the screen's centre", Sparkling() and sparkle.points[1] == env.UIParent)
clock = clock + 6
Tick()
Check("and it goes after 5 seconds", not Sparkling())
env.SlashCmdList.GLIMMER("debug")
env.SlashCmdList.GLIMMER("")
print(failed and "FAILED" or "ok")
