-- ThreatGap mock: /threatgap number hides the number beside the nameplate and shows it
-- again; the strip keeps updating, and the choice is saved. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. ((not cond and detail) and (": " .. detail) or ""))
end

--- Loads ThreatGap into a fresh mock game with these saved variables.
local function Load(db)
  local game = { clock = 0, combat = false, frames = {}, texts = {}, printed = {} }

  local function Noop() end
  -- Unknown methods (capitalised, as WoW's are) do nothing; unknown fields are nil.
  local function NewObject(methods)
    local o = { scripts = {} }
    return setmetatable(o, { __index = function(_, name)
      return methods[name] or (name:match("^%u") and Noop) or nil
    end })
  end

  local textMethods = {
    SetText = function(self, text) self.text = text end,
    GetText = function(self) return self.text end,
  }
  local frameMethods = {
    SetScript = function(self, script, fn) self.scripts[script] = fn end,
    GetFrameLevel = function() return 1 end,
    GetWidth = function() return 100 end,
    CreateFontString = function()
      local text = NewObject(textMethods)
      text.text = ""
      game.texts[#game.texts + 1] = text
      return text
    end,
  }
  local function NewFrame()
    local f = NewObject(frameMethods)
    game.frames[#game.frames + 1] = f
    return f
  end
  local plate = NewObject(frameMethods)
  plate.UnitFrame = false -- no health bar of its own: the widget hangs off the plate

  -- Threat on the mob reads plain as "target" and is hidden as "nameplate1", as on Forever.
  local function Threat(unit, mob)
    if unit ~= "player" then return nil end
    if mob == "nameplate1" then return SECRET, SECRET, SECRET, SECRET, SECRET end
    if mob == "target" then return false, 0, 50, 50, 1000 end
  end

  game.env = setmetatable({
    CreateFrame = NewFrame,
    C_NamePlate = { GetNamePlateForUnit = function(unit) return unit == "nameplate1" and plate or nil end },
    C_UnitAuras = { GetPlayerAuraBySpellID = function() return nil end },
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) game.printed[#game.printed + 1] = msg end },
    UnitDetailedThreatSituation = Threat,
    UnitIsUnit = function(a, b)
      return a == b or (a == "nameplate1" and b == "target") or (a == "target" and b == "nameplate1")
    end,
    UnitCanAttack = function() return true end,
    UnitExists = function(unit) return unit == "player" or unit == "target" end,
    UnitName = function() return "Mob" end,
    UnitClass = function() return "Warrior", "WARRIOR" end,
    UnitAffectingCombat = function() return game.combat end,
    InCombatLockdown = function() return game.combat end,
    GetTime = function() return game.clock end,
    GetShapeshiftFormID = function() return nil end,
    GetNumShapeshiftForms = function() return 0 end,
    IsInInstance = function() return false end,
    IsInRaid = function() return false end,
    GetNumSubgroupMembers = function() return 0 end,
    issecretvalue = function(v) return v == SECRET end,
    tremove = table.remove,
    wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
    SlashCmdList = {},
    ThreatGapCharDB = db,
  }, { __index = function(_, k)
    if k == "ThreatGapCharDB" then return nil end -- not saved yet
    local v = _G[k]; if v ~= nil then return v end return M
  end })

  assert(loadfile(path, "t", game.env))("ThreatGap")

  function game.Fire(event, ...)
    for _, f in ipairs(game.frames) do
      if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  function game.Tick(seconds)
    game.clock = game.clock + seconds
    for _, f in ipairs(game.frames) do
      if f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end
    end
  end
  function game.Slash(input)
    game.printed = {}
    game.env.SlashCmdList.THREATGAP(input)
    return table.concat(game.printed, "\n")
  end
  --- The number beside the plate, "" when none.
  function game.Number() return game.texts[1] and game.texts[1].text end
  --- How many values the strips were fed so far.
  function game.Fed()
    local report = game.Slash("")
    local hidden, plain = report:match("fed (%d+) hidden and (%d+) plain")
    return tonumber(hidden) + tonumber(plain), report
  end

  game.Fire("ADDON_LOADED", "ThreatGap")
  game.Fire("PLAYER_ENTERING_WORLD")
  game.Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
  return game
end

local g = Load(nil)
Check("shown by default", g.Number() == "-1000", tostring(g.Number()))

local said = g.Slash("number")
Check("/threatgap number hides it", g.Number() == "", tostring(g.Number()))
Check("... says so", said:find("Hiding the number", 1, true) ~= nil, said)
Check("... and saves it", g.env.ThreatGapCharDB.hideNumber == true)
g.Fire("PLAYER_TARGET_CHANGED")
Check("stays hidden on a refresh", g.Number() == "")

local before, report = g.Fed()
Check("/threatgap reports it hidden", report:find("Number beside the nameplate: hidden", 1, true) ~= nil, report)
Check("/threatgap still works the number out", report:find("nameplate1 (Mob): -1000, green", 1, true) ~= nil, report)
g.Fire("UNIT_THREAT_LIST_UPDATE", "nameplate1")
Check("the strip still updates", g.Fed() > before)
-- Out of combat the timer keeps refreshing while a plate has a number, hidden or not.
before = g.Fed()
g.Tick(30)
Check("the timer keeps refreshing the strip", g.Fed() > before)

g.Slash("number on")
Check("/threatgap number on shows it", g.Number() == "-1000", tostring(g.Number()))
Check("... and clears the saved choice", g.env.ThreatGapCharDB.hideNumber == nil)
g.Slash("number on")
Check("on twice stays on", g.Number() == "-1000")
g.Slash("Number OFF")
Check("/threatgap number off hides it, any case", g.Number() == "")
g.Slash("number")
Check("/threatgap number flips it back", g.Number() == "-1000")

said = g.Slash("tank")
Check("the view commands still work", said:find("Always showing the tank view", 1, true) ~= nil, said)

local saved = Load({ hideNumber = true })
Check("hidden after a reload when saved hidden", saved.Number() == "", tostring(saved.Number()))
local _, savedReport = saved.Fed()
Check("... and reported hidden", savedReport:find("Number beside the nameplate: hidden", 1, true) ~= nil)

print(failed and "FAILED" or "ok")
