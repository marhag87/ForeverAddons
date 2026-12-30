clock = 0
-- Upkeep mock: class self buffs read from auras. Mode "mage": Arcane Intellect and the
-- armors. Mode "paladin": an aura, which never runs out and counts only when it is yours, and
-- Righteous Fury, only while Upkeep.KeepBuff asks for it, with a 5 minute early warning.
-- Mode "druid": Mark of the Wild, which Gift of the Wild also satisfies, and Thorns.
-- Mode "target": a paladin's target row offers blessings to players, not to friendly NPCs or
-- pets, and keeps offering them in rested areas and while mounted, where the reminders on
-- you hide. Asserts (PASS/FAIL).
local path, mode = ...
local restingNow, mountedNow = false, false
local target -- { player = true for a player, pet = true for a pet }, nil for no target

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local combat, lockdown = false, false
local frames, buttons = {}, {}
local auras = {}  -- { name, duration, expirationTime, sourceUnit, spellId } on you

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

local KNOWN = ({
  -- Devotion Aura rank 2, Retribution Aura rank 1, Righteous Fury, a spell Upkeep doesn't list
  paladin = { [10290] = true, [7294] = true, [25780] = true, [31337] = true },
  target = { [19740] = true }, -- Blessing of Might rank 1
  -- Arcane Intellect ranks 1-5
  magetarget = { [1459] = true, [1460] = true, [1461] = true, [10156] = true, [10157] = true },
  -- Mark of the Wild rank 7, Thorns rank 6
  druidtarget = { [9885] = true, [9910] = true },
  druid = { [9885] = true, [9910] = true },
  -- Fortitude rank 6, Prayer of Fortitude rank 2, Divine Spirit rank 4, Shadow Protection rank 3
  priesttarget = { [10938] = true, [21564] = true, [27841] = true, [10958] = true },
})[mode] or { [1459] = true, [1460] = true, [1461] = true, [168] = true, [7300] = true, [7301] = true, [7302] = true }
local NAMES = {
  [10290] = "Devotion Aura", [7294] = "Retribution Aura", [25780] = "Righteous Fury", [31337] = "Some Buff",
  [1461] = "Arcane Intellect", [7301] = "Frost Armor", [7302] = "Ice Armor", [19740] = "Blessing of Might",
  [10157] = "Arcane Intellect", [23028] = "Arcane Brilliance", [9885] = "Mark of the Wild", [21850] = "Gift of the Wild",
  [9910] = "Thorns", [10938] = "Power Word: Fortitude", [21564] = "Prayer of Fortitude", [27841] = "Divine Spirit",
  [10958] = "Shadow Protection",
}
local targetAuras = {} -- auras on the target, readable out of combat

local env = setmetatable({
  CreateFrame = NewFrame,
  CooldownFrame_Set = function(cd, start, duration) cd.sweep = { start = start, duration = duration } end,
  CooldownFrame_Clear = function(cd) cd.sweep = nil end,
  UnitClass = function()
    if mode == "paladin" or mode == "target" then return "Paladin", "PALADIN" end
    if mode == "druidtarget" or mode == "druid" then return "Druid", "DRUID" end
    if mode == "priesttarget" then return "Priest", "PRIEST" end
    return "Mage", "MAGE"
  end,
  InCombatLockdown = function() return lockdown end,
  UnitAffectingCombat = function() return combat end,
  IsResting = function() return restingNow end,
  IsMounted = function() return mountedNow end,
  GetTime = function() return clock end,
  RegisterStateDriver = function(f, state, cond) f.driver = cond end,
  IsSpellKnown = function(id) return KNOWN[id] == true end,
  IsPlayerSpell = function() return false end,
  C_Spell = {
    GetSpellName = function(id) return NAMES[id] end,
    GetSpellTexture = function(id) return id end,
  },
  -- In combat nothing on you is readable.
  C_UnitAuras = { GetAuraDataByIndex = function(unit, i, filter)
      if combat or (unit ~= "player" and unit ~= "target") then return nil end
      local list = {}
      for _, a in ipairs(unit == "target" and targetAuras or auras) do
        if filter ~= "HELPFUL|PLAYER" or a.sourceUnit == "player" then list[#list + 1] = a end
      end
      return list[i]
    end },
  UnitIsUnit = function(a, b) return a == b end,
  UnitExists = function(unit) return unit == "target" and target ~= nil end,
  UnitIsDead = function() return false end,
  UnitCanAssist = function(_, unit) return unit == "target" and target ~= nil end,
  UnitIsPlayer = function(unit) return unit == "target" and target ~= nil and target.player == true end,
  UnitPlayerControlled = function(unit)
    return unit == "target" and target ~= nil and (target.player == true or target.pet == true)
  end,
  issecretvalue = function() return false end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  SlashCmdList = {},
  Upkeep = nil,
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })
env.TargetFrame = NewFrame("Frame", "TargetFrame")
env.UIParent = NewFrame("Frame", "UIParent")
env.PlayerFrame = NewFrame("Frame", "PlayerFrame")
env.GameTooltip = NewFrame("Frame", "GameTooltip")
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
local function Aura(spellId, src, dur)
  return { name = NAMES[spellId] or ("spell " .. spellId), duration = dur or 1800,
    expirationTime = dur == 0 and 0 or clock + (dur or 1800), sourceUnit = src or "player", spellId = spellId }
end

-- The spells the shown reminder buttons cast, sorted, as "spell@unit".
local function Shown()
  local out = {}
  for _, b in ipairs(buttons) do
    if b.shown and b.attrs.spell then out[#out + 1] = b.attrs.spell .. "@" .. tostring(b.attrs.unit) end
  end
  table.sort(out)
  return table.concat(out, " ")
end
-- The spells the target row's shown buttons cast, sorted, as "spell@target".
local function TargetShown()
  local out = {}
  for _, b in ipairs(buttons) do
    if b.shown and b.attrs.spell and b.attrs.unit == "target" then out[#out + 1] = b.attrs.spell .. "@target" end
  end
  table.sort(out)
  return table.concat(out, " ")
end
-- Plain icons waiting for combat to end.
local function Plain()
  local n = 0
  for _, f in ipairs(frames) do
    if f.entry and f.shown then n = n + 1 end
  end
  return n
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

Fire("PLAYER_LOGIN")
Tick()

if mode == "paladin" then
  Check("no aura: Devotion Aura, cast on you", Shown(), "10290@player")
  auras = { Aura(19900, "party1", 0) }  -- another paladin's Fire Resistance Aura
  Tick()
  Check("another paladin's aura doesn't count", Shown(), "10290@player")
  auras = { Aura(7294, "player", 0) }
  Tick()
  Check("your Retribution Aura counts", Shown(), "")
  combat, lockdown = true, true
  clock = clock + 2000
  Tick()
  Check("in combat it doesn't run out", Plain(), 0)
  combat, lockdown = false, false
  auras = {}
  Fire("PLAYER_REGEN_ENABLED")
  Tick()
  Check("gone after combat: the one last up", Shown(), "7294@player")
  auras = { Aura(7294, "player", 0) }
  Tick()
  combat, lockdown = true, true
  Fire("UNIT_SPELLCAST_SENT", "player", "", "guid1", 10290)
  Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid1", 10290)
  clock = clock + 2000
  Tick()
  Check("cast in combat, it doesn't run out", Plain(), 0)
  combat, lockdown = false, false
  Tick()
  Check("Righteous Fury missing but not asked for", Shown(), "")
  env.Upkeep.KeepBuff(25780, true)
  Tick()
  Check("asked for: Righteous Fury", Shown(), "25780@player")
  auras[2] = Aura(25780)
  Tick()
  Check("Righteous Fury up", Shown(), "")
  auras[2].expirationTime = clock + 6 * 60
  Tick()
  Check("6 minutes left: no reminder yet", Shown(), "")
  auras[2].expirationTime = clock + 4 * 60
  Tick()
  Check("4 minutes left: the early warning", Shown(), "25780@player")
  Check("its sweep, of the 5 minute warning", Sweep(), "239 of 300")
  combat, lockdown = true, true
  clock = clock + 100
  Tick()
  Check("in combat it goes on", Sweep(), "138 of 300")
  clock = clock + 200
  Tick()
  Check("run out in combat: no sweep", Sweep(), "none")
  combat, lockdown = false, false
  auras[2].expirationTime = clock + 4 * 60
  Fire("PLAYER_REGEN_ENABLED")
  Tick()
  env.Upkeep.KeepBuff(25780, false)
  Tick()
  Check("no longer asked for", Shown(), "")
  env.Upkeep.KeepBuff(31337, true)
  Tick()
  Check("a buff Upkeep doesn't list", Shown(), "31337@player")
  env.Upkeep.KeepBuff(31337, false)
  Tick()
  Check("and off again", Shown(), "")
elseif mode == "target" then
  target = { player = true }
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("a player without your blessing: Blessing of Might", TargetShown(), "19740@target")
  target = { player = false }
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("a friendly NPC: no blessing offered", TargetShown(), "")
  target = { pet = true }
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("a pet: no blessing offered (pets can't take one)", TargetShown(), "")
  target = { player = true }
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("a player again: offered again", TargetShown(), "19740@target")
  Check("out of town: the blessing for you as well", Shown(), "19740@player 19740@target")
  -- Rested areas and mounts hide the reminders on you, not what you'd cast on your target.
  restingNow = true
  Fire("PLAYER_UPDATE_RESTING")
  Tick()
  Check("in a rested area: only the target's blessing", Shown(), "19740@target")
  restingNow, mountedNow = false, true
  Tick()
  Check("mounted: only the target's blessing", Shown(), "19740@target")
  target = { player = true }
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("mounted, a new target: offered", Shown(), "19740@target")
  mountedNow = false
  Tick()
  Check("dismounted: the blessing for you is back", Shown(), "19740@player 19740@target")
  target = nil
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("no target: none", TargetShown(), "")
elseif mode == "magetarget" or mode == "druidtarget" or mode == "priesttarget" then
  -- Class buffs on a target: what's offered for these auras on a player (or an NPC).
  local function Case(label, onTarget, want, isPlayer)
    target = { player = isPlayer ~= false }
    targetAuras = onTarget
    Fire("PLAYER_TARGET_CHANGED")
    Tick()
    Check(label, TargetShown(), want)
  end
  if mode == "magetarget" then
    Case("no Intellect: yours, at your best rank", {}, "10157@target")
    Case("someone's Arcane Brilliance counts", { Aura(23028, "party1") }, "")
    Case("a lower rank counts as missing", { Aura(1461, "party1") }, "10157@target")
    Case("your rank from someone else: nothing", { Aura(10157, "party1") }, "")
    restingNow = true
    Case("in a rested area: still offered", {}, "10157@target")
    restingNow = false
    Case("an NPC: nothing", {}, "", false)
    combat, lockdown = true, true
    Case("in combat, with nothing readable: nothing", {}, "")
    combat, lockdown = false, false
  elseif mode == "druidtarget" then
    Case("nothing up: Mark of the Wild and Thorns", {}, "9885@target 9910@target")
    Case("Gift of the Wild counts for the Mark", { Aura(21850, "party1") }, "9910@target")
    Case("Thorns up: only the Mark", { Aura(9910, "party1") }, "9885@target")
  else
    Case("nothing up: Fortitude, Divine Spirit and Shadow Protection, single-target",
      {}, "10938@target 10958@target 27841@target")
    Case("Prayer of Fortitude counts for Fortitude", { Aura(21564, "party1") }, "10958@target 27841@target")
  end
  target = nil
  Fire("PLAYER_TARGET_CHANGED")
  Tick()
  Check("no target: none", TargetShown(), "")
elseif mode == "druid" then
  Check("nothing up: Mark of the Wild and Thorns, cast on you", Shown(), "9885@player 9910@player")
  auras = { Aura(21850, "party1"), Aura(9910, "party1", 600) }
  Tick()
  Check("someone's Gift of the Wild and Thorns count", Shown(), "")
  auras = { Aura(9884), Aura(9910, "player", 600) }
  Tick()
  Check("a lower rank of the Mark counts as missing", Shown(), "9885@player")
  Check("its sweep, of the whole half hour", Sweep(), "1799 of 1800")
  auras = { Aura(9885) }
  Tick()
  Check("Thorns gone: Thorns", Shown(), "9910@player")
  Check("missing: no sweep", Sweep(), "none")
else
  Check("nothing up: Arcane Intellect and Ice Armor", Shown(), "1461@player 7302@player")
  auras = { Aura(1461, "party1"), Aura(7301) }  -- another mage's Intellect, your Frost Armor
  Tick()
  Check("anyone's Intellect and Frost Armor count", Shown(), "")
  auras = { Aura(23028, "party1"), Aura(7301) }
  Tick()
  Check("Arcane Brilliance counts", Shown(), "")
  auras = { Aura(1460, "party1"), Aura(7301) }
  Tick()
  Check("a lower rank of Intellect counts as missing", Shown(), "1461@player")
  auras = { Aura(1461), Aura(7301, "player", 1800) }
  auras[2].expirationTime = clock + 5
  Tick()
  clock = clock + 10
  combat, lockdown = true, true
  Tick()
  Check("Frost Armor running out in combat: a plain icon", Plain(), 1)
  Check("run out: no sweep", Sweep(), "none")
  combat, lockdown = false, false
  auras = { Aura(1461) }
  Fire("PLAYER_REGEN_ENABLED")
  Tick()
  Check("after combat: Frost Armor, the one last up", Shown(), "7301@player")
end
print(failed and "FAILED" or "ok")
