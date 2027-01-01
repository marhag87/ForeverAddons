-- Upkeep mock: several enchants on one weapon (a Shaman's Windfury beside a sharpening stone
-- or a totem's), told apart by their buff frame buttons, and reminders other addons add in
-- order to the group hidden in combat. Asserts (PASS/FAIL).
local path = ...
local clock = 1000

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local combat, lockdown = false, false
local frames, buttons = {}, {}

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
    if method == "SetPoint" then return function(self, ...) self.point = { ... } end end
    -- Sizes may be hidden: a table stands in, as comparing or adding it is an error too.
    if method == "GetWidth" or method == "GetHeight" then return function() return {} end end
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


local lines = {}   -- the main hand's enchant lines
local enchants = {} -- its buff frame buttons, as ends

local function Button16(ends)
  return { auraType = "TempEnchant", buttonInfo = { ID = 16, expirationTime = ends }, IsShown = function() return true end }
end

local env = setmetatable({
  CreateFrame = NewFrame,
  CooldownFrame_Set = function(cd, start, duration) cd.sweep = { start = start, duration = duration } end,
  CooldownFrame_Clear = function(cd) cd.sweep = nil end,
  UnitClass = function() return "Shaman", "SHAMAN" end,
  Enum = { ItemClass = { Consumable = 0, Weapon = 2 }, ItemWeaponSubclass = { Fishingpole = 20 } },
  GetInventoryItemID = function(_, slot) return slot == 16 and 1234 or nil end,
  C_Item = { GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 2, 1 end, GetItemCount = function() return 0 end },
  C_TooltipInfo = { GetInventoryItem = function()
      local out = { { leftText = "Stone Axe" } }
      for _, l in ipairs(lines) do out[#out + 1] = { leftText = l } end
      return { lines = out }
    end },
  BuffFrame = {
    IsVisible = function() return true end,
    IsExpanded = function() return true end,
    AuraContainer = { GetChildren = function()
      local out = {}
      for i, e in ipairs(enchants) do out[i] = Button16(e) end
      return table.unpack(out)
    end },
  },
  InCombatLockdown = function() return lockdown end,
  UnitAffectingCombat = function() return combat end,
  IsResting = function() return false end,
  IsMounted = function() return false end,
  GetTime = function() return clock end,
  RegisterStateDriver = function(f, state, cond) f.driver = cond end,
  IsSpellKnown = function(id) return id == 8232 end, -- Windfury Weapon rank 1
  IsPlayerSpell = function() return false end,
  C_Spell = { GetSpellName = function() return "spell" end, GetSpellTexture = function(id) return id end },
  C_UnitAuras = { GetAuraDataByIndex = function() return nil end },
  UnitExists = function() return false end,
  issecretvalue = function() return false end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  SlashCmdList = {},
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })
env.TargetFrame = NewFrame("Frame", "TargetFrame")
env.UIParent = NewFrame("Frame", "UIParent")
env.PlayerFrame = NewFrame("Frame", "PlayerFrame")
env.GameTooltip = NewFrame("Frame", "GameTooltip")
env.Upkeep = {}
env.UpkeepDB = {}

assert(loadfile(path, "t", env))("Upkeep")

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick(seconds)
  clock = clock + (seconds or 1)
  for _, f in ipairs(frames) do
    if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end
  end
end
-- The shown buttons' spells and items in each row, left to right: "own | hidden in combat".
local function Shown()
  local own, calm = {}, {}
  for _, b in ipairs(buttons) do
    if b.shown and b.attrs.type then
      local to = rawget(b.parent, "driver") and calm or own
      to[#to + 1] = tostring(b.attrs.spell or b.attrs.item)
    end
  end
  return table.concat(own, " ") .. " | " .. table.concat(calm, " ")
end
-- The seconds left on the first shown button's sweep.
local function Left()
  for _, b in ipairs(buttons) do
    if b.shown and b.attrs.type then
      local s = b.cooldown.sweep
      return s and math.floor(s.start + s.duration - clock + 0.5) or "none"
    end
  end
  return "no button"
end

local failed = false
local function Check(label, got, want)
  if got ~= want then failed = true end
  print((got == want and "PASS " or "FAIL ") .. label
    .. (got == want and "" or (": got [" .. tostring(got) .. "], want [" .. tostring(want) .. "]")))
end
-- Fights hide the tooltip's names from the addon's point of view: it doesn't read them.
local function Fight(on)
  combat = on
end

lines, enchants = { "Weighted +8 (30 min)", "Windfury 1 (60 min)" }, { clock + 1800, clock + 3600 }
Fire("PLAYER_LOGIN")
Tick()
Check("both on: no reminder", Shown(), " | ")
Fight(true)
Tick()
Check("both on, in combat", Shown(), " | ")
-- The stone runs out mid-fight.
Tick(1810)
enchants = { 4600 }
Tick()
Check("the stone ran out in combat: no reminder", Shown(), " | ")
Fight(false)
lines = { "Windfury 1 (29 min)" }
Tick()

-- Windfury ends first while a stone stays on.
lines, enchants = { "Weighted +8 (30 min)", "Windfury 1 (4 min)" }, { clock + 1790, clock + 220 }
Tick()
Check("Windfury running out", Shown(), "8232 | ")
Check("its own time, not the stone's", Left(), 219)
Fight(true)
Tick()
Check("still its own time in combat", Left(), 218)
table.remove(enchants, 2)
Tick(230)
Check("it ran out under a stone: a gap", Shown(), "8232 | ")
Check("and nothing left to sweep", Left(), "none")
-- A totem's enchant comes and is renewed.
enchants[2] = clock + 10
Tick()
Check("a totem's enchant isn't yours", Left(), "none")
enchants[2] = clock + 10
Tick(5)
Check("nor when it's renewed", Shown(), "8232 | ")
Fight(false)
lines, enchants = { "Weighted +8 (20 min)" }, { enchants[1] }
Tick()
Check("bare after the fight", Shown(), "8232 | ")
Fight(true)
Tick()
Check("bare in combat, with the stone on", Shown(), "8232 | ")
enchants[2] = clock + 3600
Tick()
Fight(false)
lines = { "Weighted +8 (20 min)", "Windfury 1 (60 min)" }
Tick()
Check("put on in combat", Shown(), " | ")

-- Only the tooltip's whole minutes are known until the buff frame can be read.
env.BuffFrame.IsVisible = function() return false end
lines, enchants = { "Windfury 1 (4 min)" }, { clock + 200 }
Tick()
env.BuffFrame.IsVisible = function() return true end
Fight(true)
Tick()
Check("found again from whole minutes", Left(), 198)
Fight(false)
lines, enchants = { "Windfury 1 (60 min)" }, { clock + 3600 }
Tick()

-- The group hidden in combat.
local function Add(id, order, more)
  local info = { icon = 1, click = { type = "item", item = id }, combat = false, order = order }
  for k, v in pairs(more or {}) do info[k] = v end
  env.Upkeep.AddReminder(id, info)
end
Add("c", 3)
Add("a", 1)
Add("b", 2)
Tick()
Check("in the order given", Shown(), " | a b c")
Add("c", 0)
Tick()
Check("moved to the front", Shown(), " | c a b")
env.Upkeep.AddReminder("own", { icon = 1, click = { type = "item", item = "own" } })
Tick()
Check("one of the others comes before them", Shown(), "own | c a b")
local calm
for _, b in ipairs(buttons) do
  if b.shown and b.attrs.item == "c" then calm = b.parent end
end
Check("hidden in combat", calm.driver, "[combat] hide; show")
Check("after the other's button", calm.point[4], 26)
env.Upkeep.RemoveReminder("own")
Tick()
Check("beside the others' row", calm.point[2] ~= nil and calm.point[2].kind, "Frame")
Check("moves up when it goes", calm.point[4], 0)
combat, lockdown = true, true
Add("d", 4)
env.Upkeep.RemoveReminder("c")
Tick()
combat, lockdown = false, false
Fire("PLAYER_REGEN_ENABLED")
Check("changes in combat wait for its end", Shown(), " | a b d")
Add("a", nil, { combat = true })
Tick()
Check("moved between the groups", Shown(), "a | b d")

print(failed and "FAILED" or "ok")
