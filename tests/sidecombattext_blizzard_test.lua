-- SideCombatText against Blizzard_CombatText itself: both run side by side in one mock game on
-- the same random stream of plain events (every scroll mode, with this addon's own copy of
-- Blizzard's tables and with Blizzard's), and every line on screen is compared each frame: text,
-- colour, size, alpha and position, which must differ only by the shift. Asserts (PASS/FAIL).
--
-- Needs Blizzard's files, which aren't in this repo; not run by run.sh. Fetch them first:
--   mkdir -p /tmp/blz && for f in Shared/CombatTextConstants.lua Mainline/CombatTextConstantsOverrides.lua \
--     Shared/CombatTextUtil.lua Mainline/CombatTextUtilOverrides.lua Shared/CombatText.lua; do
--     gh api "repos/Gethe/wow-ui-source/contents/Interface/AddOns/Blizzard_CombatText/$f?ref=forever" \
--       -H "Accept: application/vnd.github.raw" > /tmp/blz/$(basename $f); done
-- then: <lua> sidecombattext_blizzard_test.lua ../SideCombatText/SideCombatText.lua /tmp/blz
local ourPath, blzDir = ...
local failed = false

local function NewObject(methods)
  local o = { scripts = {}, hooks = {}, events = {} }
  return setmetatable(o, { __index = function(_, name)
    return methods[name] or (name:match("^%u") and function() end) or nil
  end })
end

local cvars, eventInfo, health
local shownCount
local textMethods = {
  SetText = function(self, v) self.text = v or "" end,
  SetFormattedText = function(self, fmt, ...) self.text = string.format(fmt, ...) end,
  SetFontObject = function(self, font) self.font = font; self.height = nil end,
  SetTextHeight = function(self, h) self.height = h end,
  SetTextColor = function(self, r, g, b) self.color = { r, g, b } end,
  SetAlpha = function(self, a)
    if a == 1 and self.alpha ~= 1 then shownCount = shownCount + 1; self.shownAt = shownCount end
    self.alpha = a
  end,
  Show = function(self) self.shown = true end,
  Hide = function(self) self.shown = false end,
  ClearAllPoints = function(self) self.x, self.y = nil, nil end,
  SetPoint = function(self, _, _, _, x, y) self.x, self.y = x, y end,
  GetTop = function(self) return self.y end,
  GetBottom = function(self) return self.y and (self.y - (self.height or 64)) end,
  SetToDefaults = function(self)
    self.height, self.alpha, self.text, self.x, self.y, self.font, self.color = nil, 1, "", nil, nil, nil, nil
  end,
}

local function Run(mode, share, seed, offset)
  cvars = {
    enableFloatingCombatText = "1", floatingCombatTextAuras_v2 = "1", floatingCombatTextCombatState_v2 = "1",
    floatingCombatTextDodgeParryMiss_v2 = "1", floatingCombatTextDamageReduction_v2 = "1",
    floatingCombatTextEnergyGains_v2 = "1", floatingCombatTextPeriodicEnergyGains_v2 = "1",
    floatingCombatTextFriendlyHealers_v2 = "1", floatingCombatTextLowManaHealth_v2 = "1",
    floatingCombatTextFloatMode_v2 = mode,
  }
  eventInfo, health, shownCount = {}, 1000, 0
  local frames = {}
  local size = { 1365.33, 768 }
  local function FrameMethods(sz)
    return {
      SetScript = function(self, s, fn) self.scripts[s] = fn end,
      RegisterEvent = function(self, e) self.events[e] = true end,
      RegisterUnitEvent = function(self, e) self.events[e] = true end,
      UnregisterEvent = function(self, e) self.events[e] = nil end,
      CreateFontString = function(self)
        local t = NewObject(textMethods)
        t.shown, t.text, t.owner = true, "", self
        self.texts = self.texts or {}
        self.texts[#self.texts + 1] = t
        return t
      end,
      Show = function(self) self.shown = true end, Hide = function(self) self.shown = false end,
      SetShown = function(self, s) self.shown = s end,
      IsShown = function(self) return self.shown end, IsVisible = function(self) return self.shown end,
      GetWidth = function() return sz and sz[1] end, GetHeight = function() return sz and sz[2] end,
    }
  end
  local function NewFrame()
    local f = NewObject(FrameMethods())
    f.shown = true
    frames[#frames + 1] = f
    return f
  end
  local function Random(s)
    local state = s
    return function(low, high)
      state = (state * 1103515245 + 12345) % 2147483648
      return low + state % (high - low + 1)
    end
  end

  local world = {
    CreateFrame = function() return NewFrame() end,
    WorldFrame = NewObject(FrameMethods(size)), UIParent = NewObject(FrameMethods(size)),
    CombatTextFont = "CombatTextFont",
    C_CVar = { GetCVar = function(n) return cvars[n] end, GetCVarBool = function(n) return cvars[n] == "1" end },
    C_CombatText = { GetCurrentEventInfo = function() return table.unpack(eventInfo, 1, eventInfo.n or 0) end,
      SetActiveUnit = function() end },
    C_Timer = { After = function() end },
    BreakUpLargeNumbers = function(v)
      local s = tostring(math.floor(tonumber(v)))
      return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
    end,
    GetPowerBarColor = function(token) return token == "MANA" and { r = 0, g = 0, b = 1 } or { r = 1, g = 1, b = 1 } end,
    PowerBarColor = {},
    Enum = { PowerType = setmetatable({}, { __index = function() return 0 end }) },
    DEFAULT_CHAT_FRAME = { AddMessage = function() end },
    UnitName = function() return "Ada One" end,
    UnitPowerType = function() return 0, "MANA" end,
    UnitPower = function() return 500 end, UnitPowerMax = function() return 1000 end,
    UnitHealth = function() return health end, UnitHealthMax = function() return 1000 end,
    UnitHasVehicleUI = function() return false end,
    issecretvalue = function() return false end,
    tremove = table.remove, unpack = table.unpack, wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
    floor = math.floor, max = math.max, abs = math.abs, format = string.format, strsub = string.sub,
    cos = function(d) return math.cos(math.rad(d)) end, sin = function(d) return math.sin(math.rad(d)) end,
    SlashCmdList = {},
    AURA_END = "<%s> fades", ABSORB_TRAILER = "(%d absorbed)", BLOCK_TRAILER = "(%d blocked)",
    RESIST_TRAILER = "(%d resisted)", COMBAT_TEXT_BLOCK_REDUCED = "Blocked (%d)",
    COMBAT_TEXT_MISS = "Miss", COMBAT_TEXT_DODGE = "Dodge", COMBAT_TEXT_ABSORB = "Absorb",
    COMBAT_TEXT_BLOCK = "Block", COMBAT_TEXT_RESIST = "Resist", COMBAT_TEXT_PARRY = "Parry",
    COMBAT_TEXT_ENTERING_COMBAT = "+Combat", COMBAT_TEXT_LEAVING_COMBAT = "-Combat",
    COMBAT_TEXT_HEALTH_LOW = "Low Health", COMBAT_TEXT_HONOR_GAINED = "Honor %s", MANA = "Mana",
    -- Blizzard's helpers
    Settings = { SetOnValueChangedCallback = function() end },
    CVarCallbackRegistry = { SetCVarCachable = function() end,
      GetCVarValueBool = function(_, n) return cvars[n] == "1" end, GetCVarValue = function(_, n) return cvars[n] end },
    FrameUtil = { RegisterFrameForEvents = function(f, list) for _, e in ipairs(list) do f:RegisterEvent(e) end end,
      UnregisterFrameForEvents = function() end },
    GetKeysArray = function(t) local k = {} for key in pairs(t) do k[#k + 1] = key end table.sort(k) return k end,
    tIndexOf = function(t, v) for i, x in ipairs(t) do if x == v then return i end end end,
    Pool_HideAndSetToDefaults = function(_, r) r:SetToDefaults(); r:Hide() end,
    CreateFontStringPool = function(parent, layer, _, _, reset, capacity)
      local pool = { active = {}, inactive = {}, n = 0 }
      function pool:Acquire()
        local fs = table.remove(self.inactive)
        if not fs then
          if self.n >= capacity then return nil end
          self.n = self.n + 1
          fs = parent:CreateFontString(nil, layer)
        end
        self.active[fs] = true
        return fs, true
      end
      function pool:Release(fs)
        if self.active[fs] then self.active[fs] = nil; reset(self, fs); self.inactive[#self.inactive + 1] = fs end
      end
      return pool
    end,
  }
  local blzEnv = setmetatable({ fastrandom = Random(seed) }, { __index = function(_, k)
    if world[k] ~= nil then return world[k] end
    return _G[k]
  end })
  blzEnv._G = blzEnv
  local ourEnv = setmetatable({ fastrandom = Random(seed) }, { __index = function(_, k)
    if k == "CombatTextConstants" or k == "CombatTextTypeInfo" then return share and blzEnv[k] or nil end
    if k == "CombatText" then return nil end
    if world[k] ~= nil then return world[k] end
    return _G[k]
  end })
  ourEnv._G = ourEnv

  for _, file in ipairs({ "CombatTextConstants.lua", "CombatTextConstantsOverrides.lua", "CombatTextUtil.lua",
      "CombatTextUtilOverrides.lua", "CombatText.lua" }) do
    assert(loadfile(blzDir .. "/" .. file, "t", blzEnv))("Blizzard_CombatText")
  end
  local blz = NewFrame()
  for k, v in pairs(blzEnv.CombatTextMixin) do rawset(blz, k, v) end
  blz.scripts.OnEvent = function(self, ...) self:OnEvent(...) end
  blz.scripts.OnUpdate = function(self, e) self:OnUpdate(e) end
  blz:OnLoad()

  assert(loadfile(ourPath, "t", ourEnv))("SideCombatText")
  local function Fire(event, ...)
    for _, f in ipairs(frames) do
      if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  Fire("ADDON_LOADED", "SideCombatText")
  Fire("PLAYER_ENTERING_WORLD")
  ourEnv.SlashCmdList.SIDECOMBATTEXT(("offset %d %d"):format(offset, offset))
  local shiftX, shiftY = offset / 100 * size[1], offset / 100 * size[2]
  local ours
  for _, f in ipairs(frames) do if f ~= blz and f.scripts.OnUpdate then ours = f end end

  local function Lines(f)
    local list = {}
    for _, t in ipairs(f.texts or {}) do
      if t.shown and (t.alpha or 0) > 0 and t.height then list[#list + 1] = t end
    end
    table.sort(list, function(a, b) return a.shownAt < b.shownAt end)
    return list
  end

  local rnd = Random(seed * 7 + 1)
  local TYPES = {
    { "DAMAGE", function() return rnd(0, 3000) end },
    { "DAMAGE_CRIT", function() return rnd(1, 3000) end },
    { "SPELL_DAMAGE", function() return rnd(1, 900) end },
    { "SPELL_DAMAGE_CRIT", function() return rnd(1, 900) end },
    -- Never your own heals: Blizzard's code leaves your name out, this addon shows it (as the
    -- game's text does on Forever).
    { "HEAL", function() return (rnd(0, 1) == 0) and "Cy Three" or "Ben Big", rnd(1, 2000) end },
    { "HEAL_CRIT", function() return "Ben Big", rnd(1, 2000) end },
    { "PERIODIC_HEAL", function() return "Ben Big", rnd(1, 300) end },
    { "SPELL_AURA_START", function() return "Lightning Shield" end },
    { "SPELL_AURA_END", function() return "Lightning Shield" end },
    { "SPELL_AURA_START_HARMFUL", function() return "Frost Nova" end },
    { "ENERGIZE", function() return rnd(0, 80), "MANA" end },
    { "PERIODIC_ENERGIZE", function() return rnd(1, 30), "MANA" end },
    { "DODGE" }, { "PARRY" }, { "MISS" }, { "SPELL_MISS" },
    { "BLOCK", function() if rnd(0, 1) == 0 then return rnd(1, 200), rnd(1, 50) end return rnd(1, 200) end },
    { "RESIST", function() if rnd(0, 1) == 0 then return rnd(1, 200), rnd(1, 50) end return 0 end },
    { "ABSORB", function() return rnd(0, 200), rnd(1, 50) end },
  }

  local worst = { x = 0, y = 0, alpha = 0, height = 0 }
  local mismatches, compared, events = 0, 0, 0
  local firstMismatch
  local lastEvent = ""
  for step = 1, 4000 do
    local roll = rnd(1, 100)
    if roll <= 30 then
      local kind = TYPES[rnd(1, #TYPES)]
      if kind[2] then eventInfo = table.pack(kind[2]()) else eventInfo = table.pack() end
      Fire("COMBAT_TEXT_UPDATE", kind[1])
      events = events + 1
      local shown = {}
      for i = 1, eventInfo.n do shown[i] = tostring(eventInfo[i]) end
      lastEvent = kind[1] .. " " .. table.concat(shown, ",")
    elseif roll == 31 then
      Fire("PLAYER_REGEN_DISABLED")
    elseif roll == 32 then
      Fire("PLAYER_REGEN_ENABLED")
    elseif roll == 33 then
      health = rnd(0, 1) == 0 and 150 or 1000
      Fire("UNIT_HEALTH", "player")
    end
    local dt = 1 / 60
    blz.scripts.OnUpdate(blz, dt)
    ours.scripts.OnUpdate(ours, dt)

    local a, b = Lines(blz), Lines(ours)
    local same = #a == #b
    for i = 1, math.min(#a, #b) do
      local p, q = a[i], b[i]
      compared = compared + 1
      if p.text ~= q.text or p.color[1] ~= q.color[1] or p.color[2] ~= q.color[2] or p.color[3] ~= q.color[3] then
        same = false
      end
      worst.x = math.max(worst.x, math.abs(p.x + shiftX - q.x))
      worst.y = math.max(worst.y, math.abs(p.y + shiftY - q.y))
      worst.alpha = math.max(worst.alpha, math.abs(p.alpha - q.alpha))
      worst.height = math.max(worst.height, math.abs(p.height - q.height))
    end
    if not same then
      mismatches = mismatches + 1
      if not firstMismatch then
        local function Show(list)
          local out = {}
          for _, t in ipairs(list) do out[#out + 1] = ("%q@%.0f,%.0f"):format(t.text, t.x, t.y) end
          return table.concat(out, " ")
        end
        firstMismatch = ("after " .. lastEvent .. ": step %d\n  blizzard: %s\n  ours:     %s"):format(step, Show(a), Show(b))
      end
    end
  end
  local ok = mismatches == 0 and worst.x < 0.01 and worst.y < 0.01 and worst.alpha < 0.001 and worst.height == 0
    and compared > 0
  if not ok then failed = true end
  print(("%s scroll mode %s, %s tables, shift %d%%: %d events, %d lines compared, %d frames differ; worst x %.2f y %.2f alpha %.3f height %d")
    :format(ok and "PASS" or "FAIL", mode, share and "Blizzard's" or "own", offset, events, compared, mismatches,
      worst.x, worst.y, worst.alpha, worst.height))
  if firstMismatch then print(firstMismatch) end
end

for _, mode in ipairs({ "1", "2", "3" }) do
  Run(mode, false, 11, 0)
  Run(mode, true, 23, 0)
  Run(mode, false, 37, 20)
end
print(failed and "FAILED" or "ok")
