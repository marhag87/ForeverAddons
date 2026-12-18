-- ComboPlate mock: the gems sit in a row above the name on your target's nameplate, light
-- with your combo points, fall back to bars when the count is secret, and never fill in
-- Blizzard's transition table. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. ((not cond and detail) and (": " .. detail) or ""))
end

--- Loads ComboPlate into a fresh mock game for a player of this class.
local function Load(class, opts)
  opts = opts or {}
  local game = {
    class = class, form = nil, points = 0, maxPoints = 5, target = nil, attackable = true,
    frames = {}, printed = {}, plates = {}, units = {},
  }

  local function Noop() end
  local function NewObject(methods)
    local o = { scripts = {}, shown = true }
    return setmetatable(o, { __index = function(_, name)
      return methods[name] or (name:match("^%u") and Noop) or nil
    end })
  end

  local frameMethods = {
    SetScript = function(self, script, fn) self.scripts[script] = fn end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false end,
    SetShown = function(self, shown) self.shown = not not shown end,
    IsShown = function(self) return self.shown end,
    SetParent = function(self, parent) self.parent = parent end,
    GetParent = function(self) return self.parent end,
    SetPoint = function(self, point, rel, relPoint, x, y)
      self.anchor = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end,
    ClearAllPoints = function(self) self.anchor = nil end,
    SetWidth = function(self, w) self.width = w end,
    SetHeight = function(self, h) self.height = h end,
    SetScale = function(self, scale) self.scale = scale end,
    SetFrameLevel = function(self, level) self.level = level end,
    GetFrameLevel = function(self) return self.level or 1 end,
    -- RogueComboPointTemplate
    Setup = function(self) self.lit, self.setup = nil, true end,
    SetActive = function(self, lit)
      if self.lit ~= lit then self.animated = true end
      self.lit = lit
    end,
    SetActiveNoAnimation = function(self, lit) self.lit, self.animated = lit, false end,
    -- StatusBar
    SetMinMaxValues = function(self, lo, hi) self.lo, self.hi = lo, hi end,
    SetValue = function(self, v) self.value = v end,
    SetStatusBarTexture = function(self, t) self.texture = t end,
  }
  local function NewFrame(kind, _, parent, template)
    local f = NewObject(frameMethods)
    f.kind, f.parent, f.template = kind, parent, template
    game.frames[#game.frames + 1] = f
    return f
  end
  local function NewPlate(unit)
    local plate = NewObject(frameMethods)
    plate.UnitFrame = { HealthBarsContainer = { healthBar = { isBar = true } },
      PlayerLevelDiffFrame = { isPill = true } }
    if not opts.noName then plate.UnitFrame.name = { isName = true } end
    plate.unit = unit
    game.plates[unit] = plate
    return plate
  end
  NewPlate("nameplate1")
  NewPlate("nameplate2")

  game.transitions = opts.noTransitions and {} or { transitions = {} }

  game.env = setmetatable({
    CreateFrame = NewFrame,
    C_NamePlate = { GetNamePlateForUnit = function(unit)
      if unit == "target" then unit = game.target end
      return unit and game.units[unit] and game.plates[unit] or nil
    end },
    C_Texture = { GetAtlasInfo = function(atlas)
      if atlas == "uf-roguecp-icon-red" then return { width = 14, height = 15 } end
      if atlas == "uf-roguecp-bg" then return { width = 24, height = 24 } end
    end },
    Enum = { PowerType = { ComboPoints = 4 } },
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) game.printed[#game.printed + 1] = msg end },
    GetComboPoints = function(unit, target)
      if opts.broken then error("broken on purpose") end
      assert(unit == "player" and target == "target")
      return game.target and game.points or 0
    end,
    UnitPowerMax = function(unit, power)
      assert(unit == "player" and power == 4)
      return game.maxPoints
    end,
    UnitExists = function(unit) return unit == "target" and game.target ~= nil end,
    UnitCanAttack = function() return game.attackable end,
    UnitClass = function() return game.class, game.class:upper() end,
    GetShapeshiftFormID = function() return game.form end,
    RogueComboPointTransitions = game.transitions,
    issecretvalue = function(v) return v == SECRET end,
    SlashCmdList = {},
  }, { __index = function(_, k)
    local v = _G[k]; if v ~= nil then return v end return M
  end })

  assert(loadfile(path, "t", game.env))("ComboPlate")

  function game.Fire(event, ...)
    for _, f in ipairs(game.frames) do
      if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  function game.Slash()
    game.printed = {}
    game.env.SlashCmdList.COMBOPLATE("")
    return table.concat(game.printed, "\n")
  end
  --- A mob's plate comes into view.
  function game.PlateAdded(unit)
    game.units[unit] = true
    game.Fire("NAME_PLATE_UNIT_ADDED", unit)
  end
  --- A mob's plate goes out of view.
  function game.PlateRemoved(unit)
    game.Fire("NAME_PLATE_UNIT_REMOVED", unit)
    game.units[unit] = nil
  end
  function game.Target(unit)
    game.target = unit
    game.Fire("PLAYER_TARGET_CHANGED")
  end
  function game.Points(n, token)
    game.points = n
    game.Fire("UNIT_POWER_FREQUENT", "player", token or "COMBO_POINTS")
  end
  --- The row of gems, or nil if none was made.
  function game.Row()
    for _, f in ipairs(game.frames) do
      if f.points then return f end
    end
  end
  --- What the ring shows: "" when hidden, otherwise one letter per place: x a lit gem,
  --- o an unlit one, b the rim and stone bars of a hidden count, - nothing.
  function game.Shown()
    local row = game.Row()
    if not (row and row.shown) then return "" end
    local s = ""
    for i = 1, 5 do
      local point, rim, bar = row.points[i], row.rims[i], row.bars[i]
      assert(rim.shown == bar.shown, "rim and stone bars out of step")
      if point.shown then s = s .. (point.lit and "x" or "o")
      elseif bar.shown then s = s .. "b"
      else s = s .. "-" end
    end
    return s
  end

  game.Fire("PLAYER_ENTERING_WORLD")
  game.PlateAdded("nameplate1")
  game.PlateAdded("nameplate2")
  return game
end

-- A rogue builds points on one mob, then another.
local g = Load("Rogue")
Check("nothing made before there are points", g.Row() == nil)
g.Target("nameplate1")
Check("no gems at no points", g.Shown() == "")
Check("... and still nothing made", g.Row() == nil)
g.Points(1)
local row = g.Row()
Check("first point: one gem lit", g.Shown() == "x----", g.Shown())
Check("... on the target's plate", row.parent == g.plates.nameplate1)
--- Whether the row's bottom middle is pinned to this frame's top middle, up (in plate
--- units) above it.
local function RowOn(r, isRel, up)
  local a = r.anchor
  return a and a.point == "BOTTOM" and a.rel and a.rel[isRel] == true and a.relPoint == "TOP"
    and a.x == 0 and math.abs(a.y - up / 0.48) < 1e-9, a and
    ("%s %s %.3f %.3f"):format(tostring(a.point), tostring(a.relPoint), a.x or 0, a.y or 0)
end
Check("... just above the mob's name", RowOn(row, "isName", 2))
-- Gems are 20 wide and 4 apart, left to right from the row's left end; the row is as wide
-- as five, so it stays centred over the name.
local function GemAt(r, i, x)
  local a = r.points[i].anchor
  return a and a.point == "LEFT" and a.rel == r and a.relPoint == "LEFT" and a.x == x and a.y == 0
end
Check("gems left to right, 24 apart", GemAt(row, 1, 0) and GemAt(row, 2, 24) and GemAt(row, 5, 96))
Check("... the row as wide as five gems", row.width == 5 * 20 + 4 * 4, tostring(row.width))
Check("... with the gem's animation", row.points[1].animated == true)
Check("... at 80% of the portrait ring's scale", row.scale == 0.48, tostring(row.scale))
Check("Blizzard's own gem template", row.points[1].template == "RogueComboPointTemplate")
Check("bars ready for a secret count", row.bars[3].lo == 2 and row.bars[3].hi == 3
  and row.bars[3].texture == "uf-roguecp-icon-red" and row.rims[3].lo == 2 and row.rims[3].hi == 3
  and row.rims[3].texture == "uf-roguecp-bg")
Check("... stones over rims over gems", row.points[1].level < row.rims[1].level
  and row.rims[1].level < row.bars[1].level)
Check("empty places show nothing", not row.points[2].shown and not row.bars[2].shown)
g.Points(2)
Check("second point lights the second gem", g.Shown() == "xx---", g.Shown())
Check("... animated", row.points[2].animated == true)
g.points = 3
g.Fire("UNIT_POWER_FREQUENT", "player", "ENERGY")
Check("energy ticks don't update", g.Shown() == "xx---", g.Shown())
g.Fire("UNIT_POWER_FREQUENT", "player", SECRET)
Check("a secret power token does update", g.Shown() == "xxx--", g.Shown())
g.Points(5)
Check("five points", g.Shown() == "xxxxx", g.Shown())
g.Points(0)
Check("a finisher hides the row", g.Shown() == "")
Check("... and puts the gems out", not row.points[1].lit)
Check("... but it stays on the plate", row.parent == g.plates.nameplate1)
g.Points(1)
Check("the next point animates again", g.Shown() == "x----" and row.points[1].animated == true)

g.points = 0 -- points stay on the mob they were built on
g.Target("nameplate2")
Check("new target with no points: hidden", g.Shown() == "")
Check("... and moved to its plate", row.parent == g.plates.nameplate2)
g.points = 2
g.Fire("COMBO_TARGET_CHANGED")
Check("points moved to the new target show", g.Shown() == "xx---", g.Shown())
g.points = 4
g.Target("nameplate1")
Check("back on a target with points: shown at once", g.Shown() == "xxxx-", g.Shown())
Check("... without animation", row.points[1].animated == false and row.points[4].animated == false)

g.PlateRemoved("nameplate1")
Check("the target's plate going away hides the row", g.Shown() == "")
Check("... and lets go of the plate", row.parent == nil)
g.PlateAdded("nameplate1")
Check("it comes back with the plate", g.Shown() == "xxxx-" and row.parent == g.plates.nameplate1)
-- The plate is reused for another mob while the row is on it: it must not stay there.
g.target = nil
g.PlateAdded("nameplate1")
Check("a reused plate drops the row", g.Shown() == "" and row.parent == nil)
g.Target(nil)
Check("no target: hidden", g.Shown() == "")

g.Target("nameplate1")
g.maxPoints = 3
g.Points(3)
Check("three-point maximum shows three gems", g.Shown() == "xxx--", g.Shown())
Check("... in a row three wide, centred", g.Row().width == 3 * 20 + 2 * 4, tostring(g.Row().width))
g.maxPoints = 5
g.Fire("UNIT_MAXPOWER", "player", "COMBO_POINTS")
Check("back to five", g.Shown() == "xxx--", g.Shown())

-- Secret count: rim and stone bars, fed the hidden value, in place of the gems.
g.Points(SECRET)
Check("secret count: bars in every place", g.Shown() == "bbbbb", g.Shown())
Check("... fed the hidden value", row.bars[1].value == SECRET and row.bars[5].value == SECRET
  and row.rims[1].value == SECRET and row.rims[5].value == SECRET)
Check("... with the gems put out", not row.points[1].lit and not row.points[3].lit)
g.maxPoints = 3
g.Points(SECRET)
Check("... only up to the maximum", g.Shown() == "bbb--", g.Shown())
g.maxPoints = 5
g.attackable = false
g.Points(SECRET)
Check("secret count on something you can't attack: hidden", g.Shown() == "")
g.attackable = SECRET
g.Points(SECRET)
Check("... shown when that's secret too", g.Shown() == "bbbbb", g.Shown())
g.attackable = true
g.Points(2)
Check("readable again: gems, no bars", g.Shown() == "xx---", g.Shown())

local said = g.Slash()
Check("/comboplate reports the count", said:find("Combo points on your target: 2", 1, true) ~= nil, said)
Check("... and that it was hidden at times", said:find("readable at times, hidden at others", 1, true) ~= nil, said)
Check("... and the plate", said:find("nameplate: found", 1, true) ~= nil, said)

-- A druid: readable points show in any form, as the portrait's ring does; a secret count
-- only in Cat Form.
local d = Load("Druid")
d.Target("nameplate1")
d.Points(2)
Check("druid: readable points show", d.Shown() == "xx---", d.Shown())
d.Points(SECRET)
Check("druid out of Cat Form: secret count hidden", d.Shown() == "")
d.form = 1
d.Fire("UPDATE_SHAPESHIFT_FORM")
Check("... shown in Cat Form", d.Shown() == "bbbbb", d.Shown())

-- A warrior never gets points: nothing is made.
local w = Load("Warrior")
w.Target("nameplate1")
w.Fire("UNIT_POWER_FREQUENT", "player", "RAGE")
Check("warrior: nothing made", w.Row() == nil)
Check("no chat output without the command", #w.printed == 0)

-- Blizzard's transition table not filled in yet: light without animation, never fill it.
local n = Load("Rogue", { noTransitions = true })
n.Target("nameplate1")
n.Points(1)
Check("no transition table: gem lit without animation", n.Shown() == "x----" and n.Row().points[1].animated == false)
Check("... and the table left alone", n.transitions.transitions == nil)

-- A plate without a name: the row sits higher over the health bar, where a name would be.
local nn = Load("Rogue", { noName = true })
nn.Target("nameplate1")
nn.Points(1)
Check("no name: the row sits over the health bar", RowOn(nn.Row(), "isBar", 14))

-- An error is kept for /comboplate, not raised.
local b = Load("Rogue", { broken = true })
local ok = pcall(b.Target, "nameplate1")
Check("an error doesn't escape", ok)
local report = b.Slash()
Check("... and /comboplate shows it", report:find("Last error:.*broken on purpose") ~= nil, report)

print(failed and "FAILED" or "ok")
