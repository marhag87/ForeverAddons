clock = 0
-- Upkeep mock: a rogue's poisons. While a weapon wants one, a button for each kind in the
-- bags at the best rank carried, left click for the main hand and right click for the off
-- hand; Instant Poison when the bags hold none and Poisons is known. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local combat, lockdown = false, false
local frames, buttons = {}, {}
local timers = {}

local NAMES = {
  [6947] = "Instant Poison", [6949] = "Instant Poison II", [3775] = "Crippling Poison",
  [2892] = "Deadly Poison", [5000] = "Instant Poison Recipe Notes", [1001] = "Stone Dagger",
  [1002] = "Bone Dagger", [1003] = "Small Shield", [1004] = "Fishing Pole",
}
local unloaded = {}          -- item id -> true while its name hasn't loaded
local bag = {}               -- item ids in bag 0
local equipped = { [16] = 1001, [17] = 1002 }
local onWeapon = {}          -- slot -> the poison line on that weapon's tooltip
local knowsPoisons = false

local function NewFrame(kind, name, parent, template)
  local f = { kind = kind, template = template, attrs = {}, scripts = {}, shown = true, parent = parent }
  setmetatable(f, { __index = function(_, method)
    if method == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "HookScript" then return function() end end
    if method == "GetScript" then return function(self, s) return self.scripts[s] end end
    if method == "SetAttribute" then
      return function(self, k, v)
        if lockdown and self.template == "SecureActionButtonTemplate" then error("SetAttribute in combat") end
        self.attrs[k] = v
      end
    end
    if method == "Show" then
      return function(self)
        if lockdown and self.template == "SecureActionButtonTemplate" then error("Show in combat") end
        self.shown = true
      end
    end
    if method == "Hide" then
      return function(self)
        if lockdown and self.template == "SecureActionButtonTemplate" then error("Hide in combat") end
        self.shown = false
      end
    end
    if method == "IsShown" or method == "IsVisible" then return function(self) return self.shown end end
    if method == "GetWidth" then return function() return 100 end end
    if method == "GetHeight" then return function() return 20 end end
    if method == "GetFrameLevel" then return function() return 1 end end
    if method == "GetEffectiveScale" then return function() return 1 end end
    if method == "CreateTexture" or method == "CreateFontString" then
      return function() return NewFrame("Texture") end
    end
    -- Frame methods are capitalised; any other field a frame doesn't have is nil.
    if method:match("^%u") then return function() end end
    return nil
  end })
  frames[#frames + 1] = f
  if template == "SecureActionButtonTemplate" then buttons[#buttons + 1] = f end
  return f
end

local function Count(id)
  local n = 0
  for _, b in ipairs(bag) do
    if b == id then n = n + 5 end
  end
  return n
end

local env = setmetatable({
  CreateFrame = NewFrame,
  CooldownFrame_Set = function(cd, start, duration) cd.sweep = { start = start, duration = duration } end,
  CooldownFrame_Clear = function(cd) cd.sweep = nil end,
  UnitClass = function() return "Rogue", "ROGUE" end,
  Enum = { ItemClass = { Consumable = 0, Weapon = 2 }, ItemWeaponSubclass = { Fishingpole = 20 } },
  NUM_BAG_SLOTS = 4,
  GetInventoryItemID = function(unit, slot) return equipped[slot] end,
  C_Item = {
    GetItemInfoInstant = function(id)
      if id == 1003 then return id, nil, nil, nil, nil, 4, 6 end
      if id == 1004 then return id, nil, nil, nil, nil, 2, 20 end
      if id == 1001 or id == 1002 then return id, nil, nil, nil, nil, 2, 15 end
      return id, nil, nil, nil, nil, 0, 0
    end,
    GetItemNameByID = function(id)
      if unloaded[id] then return nil end
      return NAMES[id]
    end,
    GetItemCount = Count,
    GetItemIconByID = function(id) return "icon" .. id end,
    GetItemMaxStackSizeByID = function() return 20 end,
  },
  C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
    GetContainerItemID = function(b, slot) return b == 0 and bag[slot] or nil end,
  },
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end },
  C_TooltipInfo = {
    GetInventoryItem = function(unit, slot)
      local lines = { { leftText = NAMES[equipped[slot]] or "?" } }
      if onWeapon[slot] then lines[2] = { leftText = onWeapon[slot] } end
      return { lines = lines }
    end,
    GetBagItem = function(b, slot) return { lines = { { leftText = NAMES[bag[slot]] or "?" } } } end,
  },
  InCombatLockdown = function() return lockdown end,
  UnitAffectingCombat = function() return combat end,
  GetTime = function() return clock end,
  RegisterStateDriver = function(f, state, cond) f.driver = cond end,
  IsSpellKnown = function(id) return id == 2842 and knowsPoisons end,
  IsPlayerSpell = function() return false end,
  C_Spell = { GetSpellName = function() return nil end, GetSpellTexture = function(id) return id end },
  C_UnitAuras = { GetAuraDataByIndex = function() return nil end },
  UnitExists = function() return false end,
  issecretvalue = function() return false end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  SlashCmdList = {},
  Upkeep = nil,
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })
env.TargetFrame = NewFrame("Frame", "TargetFrame")
env.UIParent = NewFrame("Frame", "UIParent")
env.PlayerFrame = NewFrame("Frame", "PlayerFrame")
local tip = NewFrame("Frame", "GameTooltip")
tip.SetItemByID = function(self, id) self.lines = { NAMES[id] or tostring(id) } end
tip.AddLine = function(self, text) self.lines[#self.lines + 1] = text end
env.GameTooltip = tip
env.Upkeep = {}

local chunk = assert(loadfile(path, "t", env))
chunk("Upkeep")

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick()
  for _, f in ipairs(frames) do
    if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end
  end
  clock = clock + 1
end

-- The shown buttons, in order: "<item>:<slots>" for a poison (L16 = left click on the main
-- hand, R17 = right click on the off hand), "spell<id>" for a spell; a trailing * if it glows.
local function Shown()
  local out = {}
  for _, b in ipairs(buttons) do
    if b.shown then
      local a, s = b.attrs, nil
      if a.type == "spell" then
        s = "spell" .. tostring(a.spell)
      else
        local item = (a.macrotext1 or a.macrotext2 or ""):match("item:(%d+)") or "?"
        local slots = {}
        if a.type1 == "macro" then slots[#slots + 1] = "L" .. a.macrotext1:match("/use (%d+)$") end
        if a.type2 == "macro" then slots[#slots + 1] = "R" .. a.macrotext2:match("/use (%d+)$") end
        s = item .. ":" .. table.concat(slots, ",")
      end
      out[#out + 1] = s .. (b.glowing and "*" or "")
    end
  end
  return table.concat(out, " ")
end

-- The sweep on the first shown button (or plain icon): "<seconds left> of <duration>".
local function Sweep()
  for _, f in ipairs(frames) do
    local cd = f.shown and (f.template == "SecureActionButtonTemplate" or f.entry) and rawget(f, "cooldown")
    if cd then
      local s = cd.sweep
      return s and ("%d of %d"):format(math.floor(s.start + s.duration - clock + 0.5), s.duration) or "none"
    end
  end
  return "no icon"
end

local failed = false
local function Check(label, got, want)
  local cond = got == want
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (": got [" .. tostring(got) .. "], want [" .. tostring(want) .. "]")))
end

local function Bags(...)
  bag = { ... }
  Fire("BAG_UPDATE_DELAYED")
  Tick()
end

Fire("PLAYER_LOGIN")
Tick()
Check("no poisons and no Poisons skill: nothing", Shown(), "")

knowsPoisons = true
Fire("SPELLS_CHANGED")
Tick()
Check("Poisons known, none in the bags: Instant Poison opens Poisons", Shown(), "spell2842")
buttons[1].scripts.OnEnter(buttons[1])
Check("its tooltip: Instant Poison and what a click does", table.concat(tip.lines, " / "),
  "Instant Poison / None in your bags. Click to open Poisons.")

Bags(6947, 3775, 6949, 5000)
Check("every kind in the bags at its best rank, both hands", Shown(), "6949:L16,R17 3775:L16,R17")
buttons[1].scripts.OnEnter(buttons[1])
Check("its tooltip says which click does what", table.concat(tip.lines, " / "),
  "Instant Poison II / Left-click: main hand. Right-click: off hand.")

combat = true
Tick()
Check("in combat, with a weapon bare: they glow", Shown(), "6949:L16,R17* 3775:L16,R17*")
combat = false
Tick()

onWeapon[16] = "Instant Poison II (30 min)"
Tick()
Check("the off hand still bare: still offered", Shown(), "6949:L16,R17 3775:L16,R17")

onWeapon[17] = "Crippling Poison (30 min)"
Tick()
Check("both poisoned: nothing", Shown(), "")

onWeapon[17] = "Crippling Poison (4 min)"
Tick()
Check("the off hand's running out: offered again", Shown(), "6949:L16,R17 3775:L16,R17")
Check("its sweep, of the 5 minute warning", Sweep(), "239 of 300")
-- The buff frame's button for it, with the exact expiry; then one for another enchant.
local enchantButton = { auraType = "TempEnchant", buttonInfo = { ID = 17, expirationTime = clock + 271 },
  IsShown = function() return true end }
env.BuffFrame = { AuraContainer = { GetChildren = function() return enchantButton end },
  IsVisible = function() return true end, IsExpanded = function() return true end }
Tick()
Check("the exact time from the buff frame", Sweep(), "270 of 300")
enchantButton.buttonInfo.expirationTime = clock + 1800
Tick()
Check("a button for another enchant: the tooltip's time", Sweep(), "239 of 300")
env.BuffFrame = nil
onWeapon[16] = nil
Tick()
Check("the main hand bare as well: missing, so no sweep", Sweep(), "none")
onWeapon[16] = "Instant Poison II (2 min)"
Tick()
Check("both running out: the one that ends first", Sweep(), "119 of 300")
onWeapon[16] = "Instant Poison II (30 min)"
Tick()
combat = true
Tick()
Check("in combat, only running out: no glow", Shown(), "6949:L16,R17 3775:L16,R17")
combat = false
onWeapon[17] = "Crippling Poison (30 min)"
Tick()

onWeapon[16] = "Instant Poison (30 min)"
Tick()
Check("rank I on the main hand with rank II in the bags: offered", Shown(), "6949:L16,R17 3775:L16,R17")
onWeapon[16] = "Instant Poison II (30 min)"
Tick()
Check("rank II on it: nothing", Shown(), "")

equipped[17], onWeapon[17] = 1003, nil
onWeapon[16] = nil
Tick()
Check("a shield in the off hand: left click only", Shown(), "6949:L16 3775:L16")

equipped[16], equipped[17] = 1004, 1002
Tick()
Check("a fishing pole and a bare off hand: right click only", Shown(), "6949:R17 3775:R17")
equipped[16] = 1001
onWeapon[16], onWeapon[17] = "Instant Poison II (30 min)", "Instant Poison II (30 min)"
Tick()

unloaded[2892] = true
Bags(2892)
onWeapon[16] = nil
Tick()
Check("a poison whose name hasn't loaded: not seen yet", Shown(), "spell2842")
unloaded[2892] = nil
local pending = timers
timers = {}
for _, fn in ipairs(pending) do fn() end
Tick()
Check("looked at again a little later: offered", Shown(), "2892:L16,R17")

Bags()
knowsPoisons = false
Fire("SPELLS_CHANGED")
Tick()
Check("no poisons and Poisons not known (below level 20): nothing", Shown(), "")

print(failed and "FAILED" or "ok")
