-- SideCombatText mock: the game's combat text messages, with plain and secret values, laid out
-- like Blizzard_CombatText but shifted by a share of the window; Blizzard's frame is hidden while
-- it's on. Secret values here error on any arithmetic, ordering, concatenation, indexing or
-- tostring, as they do for addons on Forever. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

--------------------------------------------------------------------------------------------
-- Secret values
--------------------------------------------------------------------------------------------

local INNER = {}
local function Boom() error("secret value used", 2) end
local SecretMT = {
  __index = Boom, __newindex = Boom, __add = Boom, __sub = Boom, __mul = Boom, __div = Boom,
  __unm = Boom, __mod = Boom, __pow = Boom, __concat = Boom, __len = Boom, __lt = Boom,
  __le = Boom, __call = Boom, __tostring = Boom, __eq = Boom,
}
local function Secret(v) return setmetatable({ [INNER] = v }, SecretMT) end
local function IsSecret(v) return type(v) == "table" and getmetatable(v) == SecretMT end
local function Inner(v) if IsSecret(v) then return rawget(v, INNER) end return v end

--------------------------------------------------------------------------------------------
-- The game
--------------------------------------------------------------------------------------------

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. ((not cond and detail) and (": " .. tostring(detail)) or ""))
end
local function Near(a, b) return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.01 end

local cvars = {
  enableFloatingCombatText = "1", floatingCombatTextAuras_v2 = "1", floatingCombatTextCombatState_v2 = "1",
  floatingCombatTextDodgeParryMiss_v2 = "1", floatingCombatTextDamageReduction_v2 = "1",
  floatingCombatTextEnergyGains_v2 = "1", floatingCombatTextPeriodicEnergyGains_v2 = "1",
  floatingCombatTextFriendlyHealers_v2 = "1", floatingCombatTextLowManaHealth_v2 = "1",
  floatingCombatTextFloatMode_v2 = "1",
}
local eventInfo = {}  -- what C_CombatText.GetCurrentEventInfo gives
local frames, texts, printed, timers = {}, {}, {}, {}
local uiShown = true
local shownCount = 0 -- order in which font strings were shown
local health = { 1000, 1000 }
local class, power = "SHAMAN", "MANA" -- UnitClass and UnitPowerType

local function NewObject(methods)
  local o = { scripts = {}, hooks = {}, events = {} }
  return setmetatable(o, { __index = function(_, name)
    return methods[name] or (name:match("^%u") and function() end) or nil
  end })
end

local function CheckPlain(...)
  for i = 1, select("#", ...) do
    if IsSecret((select(i, ...))) then error("secret passed where only plain values may go", 3) end
  end
end

-- What a line shows: a hyperlink's data is hidden, only its text shows.
local function Displayed(s) return (s:gsub("|H.-|h(.-)|h", "%1")) end

local function Render(fmt, ...)
  if IsSecret(fmt) then error("secret format", 3) end
  local args, secret = {}, false
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if v == nil then error("nil format argument " .. i, 3) end
    if IsSecret(v) then secret = true end
    args[i] = Inner(v)
  end
  local raw = string.format(fmt, table.unpack(args, 1, select("#", ...)))
  return Displayed(raw), secret, raw
end

local textMethods = {
  SetText = function(self, v)
    self.secretText = IsSecret(v)
    self.raw = Inner(v) or ""
    self.text = Displayed(self.raw)
  end,
  SetFormattedText = function(self, fmt, ...) self.text, self.secretText, self.raw = Render(fmt, ...) end,
  SetFontObject = function(self, font) self.font = font; self.height = nil end,
  SetTextHeight = function(self, h) CheckPlain(h); self.height = h end,
  SetWidth = function(self, w) CheckPlain(w); self.width = w end,
  SetWordWrap = function(self, on) self.wordWrap = on end,
  SetTextColor = function(self, r, g, b) self.color = { r, g, b } end,
  SetAlpha = function(self, a)
    CheckPlain(a)
    -- A message starts at full alpha: that's when it was shown.
    if a == 1 and self.alpha ~= 1 then shownCount = shownCount + 1; self.shownAt = shownCount end
    self.alpha = a
  end,
  Show = function(self) self.shown = true end,
  Hide = function(self) self.shown = false end,
  ClearAllPoints = function(self) self.x, self.y = nil, nil end,
  SetPoint = function(self, point, rel, relPoint, x, y)
    CheckPlain(point, rel, relPoint, x, y)
    self.point, self.rel, self.relPoint, self.x, self.y = point, rel, relPoint, x, y
  end,
  -- A region showing secret text has secret edges.
  GetTop = function(self) if self.secretText then return Secret(0) end return self.y end,
  GetBottom = function(self)
    if self.secretText then return Secret(0) end
    return self.y and (self.y - (self.height or 64))
  end,
}

local function FrameMethods(size)
  local methods
  methods = {
    SetScript = function(self, s, fn) self.scripts[s] = fn end,
    HookScript = function(self, s, fn) self.hooks[s] = fn end,
    RegisterEvent = function(self, e) self.events[e] = true end,
    RegisterUnitEvent = function(self, e) self.events[e] = true end,
    CreateFontString = function()
      local t = NewObject(textMethods)
      t.shown, t.text = true, ""
      texts[#texts + 1] = t
      return t
    end,
    Show = function(self)
      local was = self.shown
      self.shown = true
      if not was and self.hooks.OnShow then self.hooks.OnShow(self) end
    end,
    Hide = function(self) self.shown = false end,
    SetShown = function(self, s) if s then methods.Show(self) else methods.Hide(self) end end,
    IsShown = function(self) return self.shown end,
    IsVisible = function(self) return self.shown and uiShown end,
    GetWidth = function() return size and size[1] end,
    GetHeight = function() return size and size[2] end,
  }
  return methods
end

local function NewFrame(size)
  local f = NewObject(FrameMethods(size))
  f.shown = true
  frames[#frames + 1] = f
  return f
end

local worldSize, windowSize = { 1365.33, 768 }, { 1365.33, 768 }
local WorldFrame = NewObject(FrameMethods(worldSize))
local UIParent = NewObject(FrameMethods(windowSize))

-- Blizzard's own frame: the addon may hide and show it and hook it, never write into it.
local blizzard = NewObject(FrameMethods())
blizzard.shown = true
local blizzardLoaded = false

local function Commas(n)
  local s = tostring(math.floor(n))
  return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local env
env = setmetatable({
  CreateFrame = function() return NewFrame() end,
  WorldFrame = WorldFrame,
  UIParent = UIParent,
  CombatTextFont = "CombatTextFont",
  C_CVar = {
    GetCVar = function(name) return cvars[name] end,
    GetCVarBool = function(name) return cvars[name] == "1" end,
  },
  C_CombatText = {
    GetCurrentEventInfo = function() return table.unpack(eventInfo, 1, eventInfo.n or #eventInfo) end,
    SetActiveUnit = function() end,
  },
  C_StringUtil = {
    TruncateWhenZero = function(v)
      local n = math.floor(Inner(v))
      local s = (n == 0) and "" or tostring(n)
      return IsSecret(v) and Secret(s) or s
    end,
    WrapString = function(infix, prefix, suffix)
      local s = Inner(infix)
      local out = (s == "") and "" or ((Inner(prefix) or "") .. s .. (Inner(suffix) or ""))
      return (IsSecret(infix) or IsSecret(prefix) or IsSecret(suffix)) and Secret(out) or out
    end,
  },
  C_Timer = { After = function(delay, fn) timers[#timers + 1] = { delay, fn } end },
  BreakUpLargeNumbers = function(v)
    if IsSecret(v) then return Secret(Commas(Inner(v))) end -- it takes secrets on Forever
    return Commas(tonumber(v))
  end,
  GetPowerBarColor = function(token) return token == "MANA" and { r = 0, g = 0, b = 1 } or nil end,
  Enum = { PowerType = { Mana = 0, ComboPoints = 4 } },
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) printed[#printed + 1] = msg end },
  UnitName = function() return "Ada One" end,
  UnitPowerType = function() return 0, power end,
  UnitClass = function() return "Class", class end,
  UnitPower = function() return 500 end,
  UnitPowerMax = function() return 1000 end,
  UnitHealth = function() return health[1] end,
  UnitHealthMax = function() return health[2] end,
  UnitHasVehicleUI = function() return false end,
  issecretvalue = IsSecret,
  fastrandom = function(_, high) return high end, -- stagger: always +10
  tremove = table.remove,
  unpack = table.unpack,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  SlashCmdList = {},
  AURA_END = "<%s> fades",
  ABSORB_TRAILER = "(%d absorbed)",
  BLOCK_TRAILER = "(%d blocked)",
  RESIST_TRAILER = "(%d resisted)",
  COMBAT_TEXT_BLOCK_REDUCED = "Blocked (%d)",
  COMBAT_TEXT_MISS = "Miss", COMBAT_TEXT_DODGE = "Dodge", COMBAT_TEXT_ABSORB = "Absorb",
  COMBAT_TEXT_BLOCK = "Block", COMBAT_TEXT_RESIST = "Resist",
  COMBAT_TEXT_ENTERING_COMBAT = "+Combat", COMBAT_TEXT_LEAVING_COMBAT = "-Combat",
  COMBAT_TEXT_HEALTH_LOW = "Low Health", COMBAT_TEXT_HONOR_GAINED = "Honor %s",
  MANA = "Mana", ENERGY = "Energy", RAGE = "Rage",
}, { __index = function(_, k)
  if k == "_G" then return env end
  if k == "SideCombatTextDB" or k == "CombatTextConstants" or k == "CombatTextTypeInfo" then return nil end
  if k == "CombatText" then return blizzardLoaded and blizzard or nil end
  local v = _G[k]; if v ~= nil then return v end return M
end })

assert(loadfile(path, "t", env))("SideCombatText")
local addonFrame = frames[1]

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick(seconds)
  for _, f in ipairs(frames) do
    if f.scripts.OnUpdate and f.shown then f.scripts.OnUpdate(f, seconds) end
  end
end
local function Text(kind, ...)
  eventInfo = table.pack(...)
  Fire("COMBAT_TEXT_UPDATE", kind)
end
local function Slash(input)
  printed = {}
  env.SlashCmdList.SIDECOMBATTEXT(input)
  return table.concat(printed, "\n")
end

-- The font strings showing a message, oldest first (the probe never shows: it's at alpha 0).
local function Showing()
  local list = {}
  for _, t in ipairs(texts) do
    if t.shown and (t.alpha or 0) > 0 and t.height then list[#list + 1] = t end
  end
  table.sort(list, function(a, b) return (a.shownAt or 0) < (b.shownAt or 0) end)
  return list
end
local function Newest()
  local list = Showing()
  return list[#list]
end
-- Let every line run out. Expired lines go one frame at a time when they're next to each other
-- (Blizzard's loop skips the line after one it removes), so give it a few frames.
local function Clear()
  Tick(2)
  for _ = 1, 30 do Tick(0.01) end
end
local function Last(kind, ...)
  local before = #Showing()
  Text(kind, ...)
  if #Showing() == before then return nil end
  return Newest()
end

--------------------------------------------------------------------------------------------
-- Loading and Blizzard's frame
--------------------------------------------------------------------------------------------

Fire("ADDON_LOADED", "SideCombatText")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")
Check("Blizzard's frame left alone until it loads", blizzard.shown == true)
blizzardLoaded = true
setmetatable(blizzard, { __index = getmetatable(blizzard).__index, __newindex = function(_, k)
  error("wrote " .. tostring(k) .. " into Blizzard's frame")
end })
Fire("ADDON_LOADED", "Blizzard_CombatText")
Check("Blizzard's frame hidden once it loads", blizzard.shown == false)
blizzard:Show()
Check("... and hidden again if something shows it", blizzard.shown == false)
Check("saved: on, 30% right, 15% up", env.SideCombatTextDB.enabled == true and env.SideCombatTextDB.x == 30
  and env.SideCombatTextDB.y == 15)

--------------------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------------------

local RIGHT, UP = 0.3 * 1365.33, 0.15 * 768
local t = Last("DAMAGE", 1234)
Check("damage: -1,234 in red", t and t.text == "-1,234" and t.color[1] == 1 and t.color[2] == 0.1, t and t.text)
Check("... 30% of the window right, staggered +10", t and Near(t.x, RIGHT + 10), t and t.x)
Check("... 15% of it up from where Blizzard's starts (a new line's bottom)", t and Near(t.y, 384 - 64 + UP), t and t.y)
Check("... at Blizzard's size", t and t.height == 25 and t.font == "CombatTextFont")
local second = Last("DAMAGE", 50)
Check("the next one stacks under it", second and Near(second.y, 384 - 64 - 26 + UP), second and second.y)
Tick(0.95)
Check("they scroll up (half way at 0.95 s)", t and Near(t.y, 384 - 64 + 225 / 2 + UP), t and t.y)
Check("... still fully shown before 1.3 s", t and t.alpha == 1)
Tick(0.6)
Check("... fading after 1.3 s", t and t.alpha < 1 and t.alpha > 0, t and t.alpha)
Clear()
Check("... and gone after 1.9 s", #Showing() == 0, #Showing())

t = Last("DAMAGE", Secret(987))
Check("secret damage: -987, no separators needed", t and t.text == "-987" and t.secretText, t and t.text)
Clear()
t = Last("DAMAGE", Secret(1234))
Check("secret damage over 999: -1,234", t and t.text == "-1,234" and t.secretText, t and t.text)
Check("... its digits in a hidden link, for the zero check", t and t.raw == "|H1234|h-1,234|h", t and t.raw)
Clear()
t = Last("DAMAGE", Secret(0))
Check("secret 0 damage: an empty line", t and t.text == "" and t.raw == "", t and t.raw)
Clear()
t = Last("DAMAGE_CRIT", Secret(0))
Check("secret 0 crit: -0, as Blizzard (no zero check there)", t and t.text == "-0", t and t.text)
Clear()
t = Last("HEAL", Secret("Ben Big"), Secret(12345))
Check("secret heal: +12,345 [Ben Big]", t and t.text == "+12,345 [Ben Big]" and t.raw == t.text, t and t.raw)
Clear()
t = Last("ENERGIZE", Secret(1500), Secret("MANA"))
Check("secret mana gain: +1,500 Mana", t and t.text == "+1,500 Mana", t and t.text)
Clear()
t = Last("PERIODIC_ENERGIZE", Secret(0), Secret("MANA"))
Check("secret 0 mana tick: an empty line", t and t.text == "" and t.raw == "", t and t.raw)
Clear()
do
  local grouping = env.BreakUpLargeNumbers
  env.BreakUpLargeNumbers = function(v)
    if IsSecret(v) then error("secret value used") end
    return grouping(v)
  end
  t = Last("DAMAGE", Secret(1234))
  Check("if BreakUpLargeNumbers refuses secrets: -1234", t and t.text == "-1234", t and t.text)
  Clear()
  t = Last("DAMAGE", Secret(0))
  Check("... and 0 is still an empty line", t and t.text == "", t and t.text)
  Clear()
  env.BreakUpLargeNumbers = grouping
end
Check("plain 0 damage: nothing, as Blizzard", Last("DAMAGE", 0) == nil)

t = Last("SPELL_DAMAGE", Secret(300))
Check("spell damage: purple", t and t.text == "-300" and t.color[1] == 0.79, t and t.text)
Clear()

t = Last("DAMAGE_CRIT", Secret(456))
Check("crit: -456, starts at 30", t and t.text == "-456" and t.height == 30, t and t.height)
Check("... about 20 letters wide at that size (30 * 0.5 * 20)", t and t.width == 300, t and t.width)
Tick(0.05)
Check("... grows to 60", t and t.height == 60, t and t.height)
Check("... and its width with it", t and t.width == 600, t and t.width)
Tick(0.15)
Check("... shrinks back to 30", t and t.height == 30 and t.width == 300, t and t.height)
Clear()

t = Last("HEAL", Secret("Ben Big"), Secret(2330))
Check("a line is about 20 letters wide (25 * 0.5 * 20) and one line only, so a long one ends in ...",
  t and t.width == 250 and t.wordWrap == false, t and t.width)
Clear()
local said = Slash("width 12")
t = Last("HEAL", Secret("Ben Big"), Secret(2330))
Check("/sidetext width 12: 150 wide", env.SideCombatTextDB.letters == 12 and t and t.width == 150
  and said:find("about 12 letters", 1, true) ~= nil, said)
Clear()
said = Slash("width 0")
t = Last("HEAL", Secret("Ben Big"), Secret(2330))
Check("/sidetext width 0: no cut (width 0 sizes to the text)", t and t.width == 0
  and said:find("aren't cut", 1, true) ~= nil, said)
Clear()
for _, bad in ipairs({ "abc", "-3", "2.5", "101", "" }) do
  said = Slash("width " .. bad)
  Check("/sidetext width " .. bad .. ": refused", env.SideCombatTextDB.letters == 0
    and said:find("from 0 (no cut) to 100", 1, true) ~= nil, said)
end
Slash("width 20")
timers = {}
Clear()

t = Last("SPELL_AURA_START", Secret("Lightning Shield"))
Check("aura gained: <Lightning Shield> in green", t and t.text == "<Lightning Shield>" and t.color[2] == 1, t and t.text)
t = Last("SPELL_AURA_END", Secret("Lightning Shield"))
Check("aura faded: <Lightning Shield> fades", t and t.text == "<Lightning Shield> fades", t and t.text)
t = Last("SPELL_AURA_START_HARMFUL", Secret("Frost Nova"))
Check("debuff: red", t and t.text == "<Frost Nova>" and t.color[1] == 1 and t.color[2] == 0.1)
Clear()

cvars.floatingCombatTextAuras_v2 = "0"
Fire("CVAR_UPDATE", "floatingCombatTextAuras_v2", "0")
Check("auras off in Options > Combat: not shown", Last("SPELL_AURA_START", Secret("Lightning Shield")) == nil)
cvars.floatingCombatTextAuras_v2 = "1"
Fire("CVAR_UPDATE", "floatingCombatTextAuras_v2", "1")

t = Last("HEAL", Secret("Ben Big"), Secret(500))
Check("secret heal: +500 [Ben Big]", t and t.text == "+500 [Ben Big]" and t.color[2] == 1, t and t.text)
t = Last("HEAL_CRIT", Secret("Ben Big"), Secret(900))
Check("secret crit heal: +900 [Ben Big], a crit", t and t.text == "+900 [Ben Big]" and t.height == 30, t and t.text)
t = Last("HEAL", "Ben Big", 1500)
Check("plain heal from someone else: +1,500 [Ben Big]", t and t.text == "+1,500 [Ben Big]", t and t.text)
t = Last("HEAL", "Ada One", 500)
Check("plain heal from you: +500 [Ada One], as the game shows it", t and t.text == "+500 [Ada One]", t and t.text)
t = Last("HEAL", Secret("Ada One"), Secret(400))
Check("secret heal from you: +400 [Ada One]", t and t.text == "+400 [Ada One]", t and t.text)
cvars.floatingCombatTextFriendlyHealers_v2 = "0"
Fire("CVAR_UPDATE", "floatingCombatTextFriendlyHealers_v2", "0")
t = Last("HEAL", Secret("Ben Big"), Secret(300))
Check("Friendly Healer Names off: +300", t and t.text == "+300", t and t.text)
cvars.floatingCombatTextFriendlyHealers_v2 = "1"
Fire("CVAR_UPDATE", "floatingCombatTextFriendlyHealers_v2", "1")
Clear()
t = Last("HEAL_ABSORB", Secret("Ben Big"), Secret(500), Secret(50))
Check("secret absorbed heal: +500 [Ben Big] (50 absorbed)", t and t.text == "+500 [Ben Big] (50 absorbed)", t and t.text)
t = Last("PERIODIC_HEAL", Secret("Ben Big"), Secret(80))
Check("heal over time: +80", t and t.text == "+80", t and t.text)
Clear()

t = Last("ENERGIZE", 50, "MANA")
Check("mana gain: +50 Mana in mana blue", t and t.text == "+50 Mana" and t.color[3] == 1 and t.color[1] == 0, t and t.text)
t = Last("ENERGIZE", Secret(60), Secret("MANA"))
Check("secret mana gain: +60 Mana (your power type)", t and t.text == "+60 Mana", t and t.text)
Clear()
Check("plain 0 gain: nothing", Last("ENERGIZE", 0, "MANA") == nil)
class, power = "DRUID", "ENERGY"
t = Last("ENERGIZE", Secret(59), Secret("MANA"))
Check("druid in cat form, secret gain: +59 without a power name", t and t.text == "+59" and t.color[3] == 1, t and t.text)
t = Last("ENERGIZE", 20, "ENERGY")
Check("druid in cat form, plain gain: +20 Energy as Blizzard", t and t.text == "+20 Energy", t and t.text)
class, power = "WARRIOR", "RAGE"
t = Last("ENERGIZE", Secret(10), Secret("RAGE"))
Check("warrior, secret gain: +10 Rage (one power type)", t and t.text == "+10 Rage", t and t.text)
class, power = "SHAMAN", "MANA"
Clear()

t = Last("DODGE")
Check("dodge: Dodge", t and t.text == "Dodge", t and t.text)
t = Last("SPELL_MISS")
Check("spell miss: Miss in white", t and t.text == "Miss" and t.color[2] == 1)
Clear()

t = Last("RESIST", Secret(80), Secret(20))
Check("secret partial resist: -80 (20 resisted)", t and t.text == "-80 (20 resisted)", t and t.text)
t = Last("BLOCK", 100)
Check("full block: Block", t and t.text == "Block", t and t.text)
t = Last("ABSORB", 0, 120)
Check("full absorb, plain: Absorb", t and t.text == "Absorb", t and t.text)
t = Last("ABSORB", 40, 120)
Check("partial absorb, plain: -40 (120 absorbed)", t and t.text == "-40 (120 absorbed)", t and t.text)
Clear()

cvars.floatingCombatTextDamageReduction_v2 = "0"
Fire("CVAR_UPDATE", "floatingCombatTextDamageReduction_v2", "0")
t = Last("BLOCK", 100, 30)
Check("Damage Reduction off: a partial block shows Blocked (30)", t and t.text == "Blocked (30)", t and t.text)
t = Last("RESIST", 70, 30)
Check("... a partial resist shows as damage", t and t.text == "-70", t and t.text)
Check("... a full resist doesn't show", Last("RESIST", 0) == nil)
cvars.floatingCombatTextDamageReduction_v2 = "1"
Fire("CVAR_UPDATE", "floatingCombatTextDamageReduction_v2", "1")
Clear()

Fire("PLAYER_REGEN_DISABLED")
t = Newest()
Check("entering combat: +Combat", t and t.text == "+Combat", t and t.text)
Clear()
health[1] = 150
Fire("UNIT_HEALTH", "player")
t = Newest()
Check("low health: Low Health once", t and t.text == "Low Health", t and t.text)
local count = #Showing()
Fire("UNIT_HEALTH", "player")
Check("... not again while still low", #Showing() == count)
health[1] = Secret(100)
Fire("UNIT_HEALTH", "player")
Check("... secret health: nothing, no error", #Showing() == count)
health[1] = 1000
Clear()

--------------------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------------------

for i = 1, 4 do Text("DAMAGE", 10 + i) end
local list = Showing()
Check("past 130 below the start a new column opens to the side",
  #list == 4 and Near(list[4].y, 384 - 130 + UP) and Near(list[4].x, RIGHT + 10 - 80 * 1365.33 / 1024), list[4] and list[4].x)
Clear()

for i = 1, 25 do Text("DODGE") end
Check("at most 20 lines at once, as Blizzard's pool", #Showing() == 20, #Showing())
Clear()

-- Dual-box: a narrower window moves the text with it.
windowSize[1], windowSize[2] = 682.67, 768
worldSize[1], worldSize[2] = 682.67, 768
Tick(0.01)
t = Last("DAMAGE", 5)
Check("a narrower window: still 30% of its width right", t and Near(t.x, 0.3 * 682.67 + 10), t and t.x)
Clear()
windowSize[1], worldSize[1] = 1365.33, 1365.33
Tick(0.01)

said = Slash("offset 30 5")
Check("/sidetext offset 30 5 saves it", env.SideCombatTextDB.x == 30 and env.SideCombatTextDB.y == 5, said)
Check("... and says so", said:find("30% of the window's width right and 5% of its height up", 1, true) ~= nil, said)
Check("... and queues the samples", #timers == 8, #timers)
for _, timer in ipairs(timers) do timer[2]() end
timers = {}
list = Showing()
Check("the samples show, wherever the options are", #list == 8, #list)
Check("... 30% right", list[1] and Near(list[1].x, 0.3 * 1365.33 + 10), list[1] and list[1].x)
Check("... 5% up", list[1] and Near(list[1].y, 384 + 0.05 * 768 - 64), list[1] and list[1].y)
Clear()
Slash("offset 12.5")
Check("/sidetext offset 12.5 keeps the height", env.SideCombatTextDB.x == 12.5 and env.SideCombatTextDB.y == 5)
timers = {}
for _, bad in ipairs({ "1e999", "nan", "150", "20 x", "abc", "" }) do
  said = Slash("offset " .. bad)
  Check("/sidetext offset " .. bad .. ": refused, nothing saved", env.SideCombatTextDB.x == 12.5
    and env.SideCombatTextDB.y == 5 and said:find("from -100 to 100", 1, true) ~= nil and #timers == 0, said)
end
Slash("offset 20 0")

cvars.floatingCombatTextFloatMode_v2 = "2"
Fire("CVAR_UPDATE", "floatingCombatTextFloatMode_v2", "2")
t = Last("DAMAGE", 7)
Check("scrolling down: starts at the start line", t and Near(t.y, 384), t and t.y)
Tick(0.95)
Check("... and moves down", t and Near(t.y, 384 - 225 / 2), t and t.y)
Clear()
cvars.floatingCombatTextFloatMode_v2 = "3"
Fire("CVAR_UPDATE", "floatingCombatTextFloatMode_v2", "3")
t = Last("DODGE")
local x0 = t and t.x
Tick(0.95)
Check("arc: drifts sideways", t and not Near(t.x, x0), t and t.x)
Clear()
cvars.floatingCombatTextFloatMode_v2 = "1"
Fire("CVAR_UPDATE", "floatingCombatTextFloatMode_v2", "1")

--------------------------------------------------------------------------------------------
-- Switches
--------------------------------------------------------------------------------------------

cvars.enableFloatingCombatText = "0"
Fire("CVAR_UPDATE", "enableFloatingCombatText", "0")
Check("Scrolling Combat Text off in Options: nothing", Last("DAMAGE", 9) == nil)
cvars.enableFloatingCombatText = "1"
Fire("CVAR_UPDATE", "enableFloatingCombatText", "1")

uiShown = false
Check("interface hidden (Alt+Z): nothing", Last("DAMAGE", 9) == nil)
uiShown = true

said = Slash("off")
Check("/sidetext off: Blizzard's frame shows again", blizzard.shown == true, said)
Check("... and this one shows nothing", Last("DAMAGE", 9) == nil)
said = Slash("on")
Check("/sidetext on: Blizzard's hidden again", blizzard.shown == false, said)
Check("... and this one shows", Last("DAMAGE", 9) ~= nil)
Clear()

said = Slash("")
Check("/sidetext: status", said:find("On, 20% of the window's width right", 1, true) ~= nil, said)
Check("... nothing failed", said:find(" 0 failed", 1, true) ~= nil, said)
Check("... counts the secret ones", said:find("with secret values", 1, true) ~= nil, said)

print(failed and "FAILED" or "ok")
