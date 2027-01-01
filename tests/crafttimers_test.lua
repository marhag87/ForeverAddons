-- CraftTimers mock: recipe cooldowns read from an open profession (shared ones as one line,
-- short ones and other people's professions left out), the Salt Shaker and Dedicated Study,
-- the minimap button's flashing and the list, crafts that finish with the window closed.
-- AccountLink is a stub. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local clock = 200000 -- GetTime: seconds since the computer started
local SERVER0 = 1800000000
local timers = {}
local function Schedule(seconds, fn, interval)
  local t = { at = clock + seconds, fn = fn, interval = interval }
  function t.Cancel(self) self.cancelled = true end
  timers[#timers + 1] = t
  return t
end
local function RunTimers()
  while true do
    local best, index
    for i, t in ipairs(timers) do
      if not t.cancelled and t.at <= clock and (not best or t.at < best.at) then best, index = t, i end
    end
    if not best then break end
    if best.interval then best.at = best.at + best.interval else table.remove(timers, index) end
    best.fn(best)
  end
end

local frames = {}
local function NewFrame(kind, name)
  local f = { kind = kind, name = name, scripts = {}, events = {}, shown = true, lines = {} }
  setmetatable(f, { __index = function(_, method)
    if method == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "HookScript" then
      return function(self, s, fn)
        local old = self.scripts[s]
        self.scripts[s] = function(...) if old then old(...) end fn(...) end
      end
    end
    if method == "RegisterEvent" or method == "RegisterUnitEvent" then
      return function(self, e) self.events[e] = true end
    end
    if method == "Show" then return function(self) self.shown = true end end
    if method == "Hide" then
      return function(self)
        local was = self.shown
        self.shown = false
        if was and self.scripts.OnHide then self.scripts.OnHide(self) end
      end
    end
    if method == "SetShown" then return function(self, v) self.shown = v and true or false end end
    if method == "IsShown" then return function(self) return self.shown end end
    if method == "SetPoint" then
      return function(self, point, rel, relPoint, x, y) self.point = { point, rel, relPoint, x, y } end
    end
    if method == "GetPoint" then
      return function(self) if self.point then return table.unpack(self.point) end end
    end
    if method == "EnableMouse" then return function(self, v) self.mouse = v and true or false end end
    -- Dragging: StartMoving starts it; StopMovingOrSizing leaves it where the "mouse" put it.
    if method == "StartMoving" then return function(self) self.dragging = true end end
    if method == "StopMovingOrSizing" then
      return function(self)
        if self.dragging then
          self.dragging = false
          self.point = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 300, 400 }
        end
      end
    end
    if method == "GetWidth" then return function() return 140 end end
    if method == "GetCenter" then return function() return 500, 500 end end
    if method == "CreateTexture" then return function() return NewFrame("Texture") end end
    if method == "CreateAnimationGroup" then
      return function()
        local g = { playing = false }
        function g.Play(self) self.playing = true end
        function g.Stop(self) self.playing = false end
        function g.IsPlaying(self) return self.playing end
        function g.SetLooping() end
        function g.CreateAnimation() return M end
        return g
      end
    end
    if kind == "GameTooltip" then
      if method == "SetOwner" or method == "ClearLines" then return function(self) self.lines = {} end end
      if method == "AddLine" then return function(self, text) self.lines[#self.lines + 1] = text end end
      if method == "AddDoubleLine" then
        return function(self, l, r) self.lines[#self.lines + 1] = l .. " | " .. r end
      end
    end
    return function() end
  end })
  frames[#frames + 1] = f
  return f
end

-- The game
local known = { [1225469] = true } -- Dedicated Study
local spellCd = { [1225469] = { startTime = clock - 3600, duration = 23 * 3600 } }
local bags = { [15846] = 1 } -- a Salt Shaker
local itemCd = { [15846] = { 0, 0 } }
local profession -- { name, linked, recipes = { [id] = { name, learned, cd, charges, maxCharges } } }

local linkCalls, linkSpec = {}, nil
local env = setmetatable({
  CreateFrame = function(kind, name, parent, template)
    local f = NewFrame(kind, name)
    f.parent, f.template = parent, template
    return f
  end,
  Minimap = NewFrame("Frame", "Minimap"),
  UIParent = {},
  UISpecialFrames = {},
  GameTooltip = NewFrame("GameTooltip", "GameTooltip"),
  RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" }, WARRIOR = { colorStr = "ffc69b6d" } },
  C_Timer = {
    After = function(s, fn) Schedule(s, fn) end,
    NewTimer = function(s, fn) return Schedule(s, fn) end,
    NewTicker = function(s, fn) return Schedule(s, fn, s) end,
  },
  GetTime = function() return clock end,
  GetServerTime = function() return SERVER0 + math.floor(clock) end,
  UnitName = function(unit) if unit == "player" then return "Tess", "Two" end end,
  UnitClass = function() return "Mage", "MAGE" end,
  InCombatLockdown = function() return false end,
  IsPlayerSpell = function(id) return known[id] == true end,
  C_Spell = {
    GetSpellCooldown = function(id) return spellCd[id] end,
    GetSpellName = function(id) return id == 1225469 and "Dedicated Study" or nil end,
    GetSpellTexture = function() return 136000 end,
    GetSpellInfo = function() return nil end,
  },
  C_Item = {
    GetItemCount = function(id) return bags[id] or 0 end,
    GetItemNameByID = function(id) return id == 15846 and "Salt Shaker" or nil end,
    GetItemIconByID = function() return 135000 end,
  },
  C_Container = { GetItemCooldown = function(id) return itemCd[id][1], itemCd[id][2], 1 end },
  C_TradeSkillUI = {
    IsDataSourceChanging = function() return false end,
    IsTradeSkillLinked = function() return profession and profession.linked or false end,
    IsTradeSkillGuild = function() return false end,
    IsTradeSkillGuildMember = function() return false end,
    IsNPCCrafting = function() return false end,
    GetBaseProfessionInfo = function() return profession and { professionName = profession.name } or {} end,
    GetAllRecipeIDs = function()
      local ids = {}
      for id in pairs(profession and profession.recipes or {}) do ids[#ids + 1] = id end
      table.sort(ids)
      return ids
    end,
    GetRecipeInfo = function(id)
      local r = profession.recipes[id]
      return r and { name = r.name, learned = r.learned, icon = 134000 + id % 1000 }
    end,
    GetRecipeCooldown = function(id)
      local r = profession.recipes[id]
      return r and r.cd, false, r and r.charges, r and r.maxCharges
    end,
  },
  AccountLink = {
    Register = function(name, spec) linkSpec = spec; linkSpec.name = name end,
    Changed = function(name, key) linkCalls[#linkCalls + 1] = name .. ":" .. key end,
  },
  issecretvalue = function() return false end,
  wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
  print = function() end,
  SlashCmdList = {},
  CraftTimersDB = false, -- no saved variables yet
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })

local chunk = assert(loadfile(path, "t", env))
chunk("CraftTimers")

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Advance(seconds)
  local stop = clock + seconds
  while clock < stop do
    clock = clock + 0.1
    RunTimers()
  end
end
local function Now() return SERVER0 + math.floor(clock) end

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (detail and (": " .. tostring(detail)) or "")))
end

local function Mine() return env.CraftTimersDB.characters["Tess Two"].cds end
local button, list, glow
for i, f in ipairs(frames) do
  if f.kind == "Button" and f.name == "CraftTimersMinimapButton" then button = f end
  if f.kind == "GameTooltip" and f.name == "CraftTimersList" then
    list = f
    -- The glow is the last texture the button made before the list; hidden unless flashing.
    for j = i - 1, 1, -1 do
      if frames[j].kind == "Texture" then glow = frames[j] break end
    end
  end
end
local function IsFlashing() return glow.shown end
local function ListText() return list.shown and table.concat(list.lines, "\n") or "" end
local function Click() button.scripts.OnClick(button) end
local function Hover() button.scripts.OnEnter(button) end
local function Leave() button.scripts.OnLeave(button) end

Fire("ADDON_LOADED", "CraftTimers")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD", true, false)
Check("registers with AccountLink", linkSpec and linkSpec.name == "crafttimers" and linkSpec.CurrentKey() == "Tess Two")
Advance(6)

-- 1. Dedicated Study cooling down, the Salt Shaker ready.
local study = Mine().s1225469
Check("Dedicated Study recorded with its end", study and math.abs(study.e - (Now() + 22 * 3600 - 6)) <= 2,
  study and (study.e - Now()))
local salt = Mine().i15846
Check("a Salt Shaker in the bags is ready", salt and salt.e == 0 and salt.n == "Salt Shaker")

Advance(1)
Check("the button flashes for the ready Salt Shaker", IsFlashing())
Click()
local text = ListText()
Check("a click shows the list", text:find("Profession cooldowns", 1, true) and text:find("Salt Shaker | Ready", 1, true)
  and text:find("Dedicated Study | 22h 0m", 1, true), text)
Advance(1)
Check("and stops the flashing", not IsFlashing())
Click()
Check("a second click hides the list", ListText() == "")

-- Under two hours left is still cooling down (in game it showed "Ready" with 31 min left).
spellCd[1225469] = { startTime = clock - (23 * 3600 - 31 * 60), duration = 23 * 3600 }
Fire("SPELL_UPDATE_COOLDOWN")
Advance(2)
study = Mine().s1225469
Check("Dedicated Study with 31 min left isn't ready", study.e > Now() and math.abs(study.e - Now() - 31 * 60) <= 5,
  study.e - Now())
Click()
Check("the list shows its time left", ListText():find("Dedicated Study | 31m", 1, true), ListText())
Click()

-- 2. Alchemy: shared transmutes become one line; a 1-hour one and a no-cooldown one don't show.
profession = { name = "Alchemy", recipes = {
  [17187] = { name = "Transmute: Arcanite", learned = true },
  [17563] = { name = "Transmute: Undeath to Water", learned = true },
  [11479] = { name = "Transmute: Iron to Gold", learned = true },
  [11480] = { name = "Transmute: Mithril to Truesilver", learned = false },
  [3170] = { name = "Elixir of Ogre's Strength", learned = true },
} }
Fire("TRADE_SKILL_SHOW")
Advance(1)
Check("nothing cooling down: no recipe lines", Mine().r17187 == nil and Mine().r17563 == nil)
local calls = #linkCalls
profession.recipes[17187].cd = 47 * 3600
profession.recipes[17563].cd = 47 * 3600
profession.recipes[11479].cd = 3600
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(2)
local tm = Mine().r17187
Check("shared transmutes become one line", tm and tm.n == "Transmute" and #tm.m == 2 and Mine().r17563 == nil, tm and tm.n)
Check("the 1-hour transmute isn't tracked", Mine().r11479 == nil)
Check("the other account is told", #linkCalls > calls and linkCalls[#linkCalls] == "crafttimers:Tess Two")
calls = #linkCalls
for _, r in pairs(profession.recipes) do if r.cd then r.cd = r.cd - 5 end end
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(5)
Check("reading the same cooldown again changes nothing", #linkCalls == calls and Mine().r17187.e == tm.e)

-- 3. Someone else's Tailoring (a link) is ignored; your own is read.
profession = { name = "Tailoring", linked = true, recipes = {
  [18560] = { name = "Mooncloth", learned = true, cd = 95 * 3600 },
} }
Fire("TRADE_SKILL_SHOW")
Advance(1)
Check("a linked profession is ignored", Mine().r18560 == nil)
profession.linked = false
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("your own Tailoring: Mooncloth", Mine().r18560 and Mine().r18560.n == "Mooncloth")

-- 4. Charges left and the GetTime wrap.
profession = { name = "Alchemy", recipes = {
  [17187] = { name = "Transmute: Arcanite", learned = true, cd = 40 * 3600 },
  [17563] = { name = "Transmute: Undeath to Water", learned = true, cd = 40 * 3600 },
  [90001] = { name = "Charged Brew", learned = true, cd = 5 * 3600, charges = 1, maxCharges = 2 },
  [90002] = { name = "Wrapped Philter", learned = true, cd = 2 ^ 32 / 1000 + 3 * 3600 },
} }
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("a recipe with a charge left isn't cooling down", Mine().r90001 == nil)
local wrapped = Mine().r90002
Check("a cooldown read 1193 hours too long is corrected", wrapped and math.abs(wrapped.e - (Now() + 3 * 3600)) <= 2,
  wrapped and (wrapped.e - Now()))

-- A tracked transmute with half an hour left is still cooling down.
profession.recipes[17187].cd = 1800
profession.recipes[17563].cd = 1800
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("a transmute line with 30 min left counts down", Mine().r17187.e > Now()
  and math.abs(Mine().r17187.e - Now() - 1800) <= 60, Mine().r17187.e - Now())
profession.recipes[17187].cd = 40 * 3600
profession.recipes[17563].cd = 40 * 3600
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)

-- 5. Time passes: the transmute is ready, the button flashes until clicked.
profession = nil
Advance(41 * 3600)
Check("ready transmute: flashing", IsFlashing())
Click()
Check("the list says so", ListText():find("Transmute | Ready", 1, true), ListText())
Advance(1)
Check("clicked: no flashing", not IsFlashing())
Click()

-- 6. Crafted again: it flashes again once that cooldown ends.
profession = { name = "Alchemy", recipes = {
  [17187] = { name = "Transmute: Arcanite", learned = true, cd = 47 * 3600 },
  [17563] = { name = "Transmute: Undeath to Water", learned = true, cd = 47 * 3600 },
  [90002] = { name = "Wrapped Philter", learned = true },
} }
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("crafted again: cooling down, not flashing", Mine().r17187.e > Now() and not IsFlashing())
profession = nil
Advance(48 * 3600)
Check("ready again: flashing again", IsFlashing())
Click()
Click()

-- 7. The other account's character arrives through AccountLink.
env.CraftTimersDB.characters["Ada One"] = { name = "Ada One", class = "WARRIOR", cds = {
  r1317279 = { n = "Transmute: Legionite", e = Now() - 10, p = "Alchemy", m = { 1317279 } },
} }
linkSpec.OnMirrored("Ada One")
Check("a ready cooldown on the other account flashes", IsFlashing())
Click()
text = ListText()
Check("the list shows both characters, you first", text:find("Tess Two", 1, true)
  and text:find("Ada One", 1, true) and text:find("Tess Two", 1, true) < text:find("Ada One", 1, true)
  and text:find("Transmute: Legionite | Ready", 1, true), text)
Check("AccountLink only takes character records", linkSpec.Valid({ cds = {} }) and not linkSpec.Valid({}))

-- 8. Ended early (a reset): the next reading makes it ready now.
profession = { name = "Alchemy", recipes = {
  [17187] = { name = "Transmute: Arcanite", learned = true, cd = 47 * 3600 },
  [17563] = { name = "Transmute: Undeath to Water", learned = true, cd = 47 * 3600 },
} }
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
profession.recipes[17187].cd = nil
profession.recipes[17563].cd = nil
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("a cooldown that ended early is ready", Mine().r17187.e <= Now())

-- 9. Unlearned: its line goes. Reset clears the character.
profession.recipes[17187].learned = false
profession.recipes[17563].learned = false
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(1)
Check("unlearned recipes' line goes", Mine().r17187 == nil)
env.SlashCmdList.CRAFTTIMERS("reset")
Check("/ct reset clears this character", next(Mine()) == nil)
env.SlashCmdList.CRAFTTIMERS("debug")

-- 10. /ct glow: move the flash and preview it for 10 seconds.
Advance(2)
Check("nothing unseen: not flashing", not IsFlashing())
env.SlashCmdList.CRAFTTIMERS("glow 2 -1.5 40")
local g = env.CraftTimersDB.glow
Check("/ct glow saves the offset and size", g and g.x == 2 and g.y == -1.5 and g.size == 40)
Check("and previews the flash", IsFlashing())
Advance(11)
Check("the preview ends", not IsFlashing())
env.SlashCmdList.CRAFTTIMERS("glow 1 1")
Check("a new offset keeps the size", env.CraftTimersDB.glow.size == 40 and env.CraftTimersDB.glow.x == 1)
env.SlashCmdList.CRAFTTIMERS("glow reset")
Check("/ct glow reset goes back to the default", env.CraftTimersDB.glow == nil)

-- 11. Hover shows the list and counts as seeing it; a click pins it until a second click or
-- Escape.
Advance(11)
list:Hide() -- still pinned from part 7: Escape
env.CraftTimersDB.characters["Ada One"].cds.r1317279.e = Now() - 5 -- a new ready cooldown
Advance(1)
Check("something new ready: flashing", IsFlashing())
Hover()
Check("hovering shows the list, with no help text", ListText():find("Transmute: Legionite | Ready", 1, true)
  and not ListText():find("Click", 1, true) and not ListText():find("Escape", 1, true), ListText())
Check("and stops the flashing", not IsFlashing())
Leave()
Check("leaving hides it", ListText() == "")
Hover()
Click()
Leave()
Check("clicked: it stays after the mouse leaves", ListText():find("Profession cooldowns", 1, true), ListText())
Advance(2)
Check("and keeps updating", ListText():find("Profession cooldowns", 1, true))
list:Hide() -- Escape
Hover()
Leave()
Check("after Escape it's back to showing only on hover", ListText() == "")
Hover()
Click()
Click()
Check("a second click closes a pinned list", ListText() == "")
Hover()
Check("the next hover shows it", ListText():find("Profession cooldowns", 1, true), ListText())
Leave()
Check("unpinned: leaving hides it", ListText() == "")
-- 12. A pinned list can be dragged anywhere and has an X; the next pin opens where it was left.
local close
for _, f in ipairs(frames) do
  if f.template == "UIPanelCloseButton" and f.parent == list then close = f end
end
Hover()
Check("hovering: no X, no mouse, beside the button", not close.shown and not list.mouse and list.point[2] == button)
local hoverLines = table.concat(list.lines, "\n")
list.scripts.OnDragStart(list)
list.scripts.OnDragStop(list)
Check("an unpinned list can't be dragged", list.point[2] == button and env.CraftTimersDB.listPos == nil)
Click()
Check("pinned: an X and the mouse", close.shown and list.mouse)
Check("the same lines pinned as on hover, so the box keeps its size", table.concat(list.lines, "\n") == hoverLines,
  table.concat(list.lines, "\n"))
list.scripts.OnDragStart(list)
Advance(2) -- the list refreshes every second; mid-drag it must leave the list alone
Check("mid-drag the refresh leaves it where it's being dragged", list.dragging)
list.scripts.OnDragStop(list)
local pos = env.CraftTimersDB.listPos
Check("dropped: the place is kept", pos and pos[1] == "TOPLEFT" and pos[2] == "BOTTOMLEFT" and pos[3] == 300 and pos[4] == 400)
Advance(2)
Check("and the refresh keeps it there", list.point[1] == "TOPLEFT" and list.point[2] == env.UIParent and list.point[4] == 300)
close.scripts.OnClick(close)
Check("the X closes it", ListText() == "")
Hover()
Check("the next hover is beside the button again, unpinned", list.point[2] == button and not close.shown)
Leave()
Check("and goes when the mouse leaves", ListText() == "")
Hover()
Click()
Check("the next pin opens where it was left", list.point[2] == env.UIParent and list.point[4] == 300)
list:Hide() -- Escape
Check("Escape still closes it", ListText() == "")

-- 13. A craft that finishes after the window was closed (closed mid-cast; in game the line
-- stayed "Ready"). A line as 1.0.5 saved it: no craft time, no length.
profession = nil
Mine().r17187 = { n = "Transmute", i = 134187, e = Now() - 100, p = "Alchemy", m = { 17187, 17563 } }
Hover()
Leave()
spellCd[17187] = { startTime = clock, duration = 1.5 } -- only the global cooldown
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
Advance(2)
local line = Mine().r17187
Check("crafted with the window closed, nothing to read: not Ready", line.u and line.s == Now() - 2, line.u)
Hover()
Check("the list says to open the profession", ListText():find("Transmute | Open Alchemy", 1, true), ListText())
Leave()
Check("and it doesn't flash", not IsFlashing())

-- Opened after the cooldown ended: ready now.
Advance(48 * 3600)
profession = { name = "Alchemy", recipes = {
  [17187] = { name = "Transmute: Arcanite", learned = true },
  [17563] = { name = "Transmute: Undeath to Water", learned = true },
} }
Fire("TRADE_SKILL_SHOW")
Advance(1)
line = Mine().r17187
Check("opened once it's over: Ready", not line.u and line.e <= Now() and line.e >= Now() - 2)
Advance(1)
Check("and flashes", IsFlashing())
Hover()
Leave()

-- Crafted with the window open: the length is learned.
profession.recipes[17187].cd = 47 * 3600
profession.recipes[17563].cd = 47 * 3600
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
Fire("TRADE_SKILL_LIST_UPDATE")
Advance(2)
line = Mine().r17187
Check("crafted with the window open: its length is learned", line.d == 47 * 3600 and not line.u, line.d)
profession = nil
Advance(48 * 3600)

-- Closed mid-cast again, the spell's cooldown unreadable: counted from the learned length.
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17563)
local crafted = Now()
Advance(2)
line = Mine().r17187
Check("closed mid-cast: ends the learned length after the craft", not line.u and line.e == crafted + 47 * 3600,
  line.e - crafted)
Hover()
Check("the list counts down", ListText():find("Transmute | 1d 23h", 1, true), ListText())
Leave()

-- The spell's cooldown, when the game gives it, wins over the length (and teaches it).
Advance(48 * 3600)
line.d = nil
spellCd[17187] = { startTime = clock + 0.5, duration = 46 * 3600 }
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 17187)
crafted = Now()
Advance(2)
line = Mine().r17187
Check("closed mid-cast: the spell's cooldown is used", math.abs(line.e - (crafted + 46 * 3600)) <= 2,
  line.e - crafted)
Check("and its length kept", line.d == 46 * 3600, line.d)

-- Other spells change nothing.
calls = #linkCalls
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 116) -- Frostbolt
Advance(2)
Check("a spell that isn't a cooldown recipe changes nothing", #linkCalls == calls)

-- Specced out of Dedicated Study: its line goes, but not before the spells have loaded.
Check("Dedicated Study still listed", Mine().s1225469 ~= nil)
known[1225469] = nil
Fire("PLAYER_ENTERING_WORLD", false, true)
Fire("SPELL_UPDATE_COOLDOWN")
Advance(2)
Check("kept while the spells may still be loading", Mine().s1225469 ~= nil)
known[1225469] = true
Advance(5)
Check("kept once they've loaded", Mine().s1225469 ~= nil)
calls = #linkCalls
known[1225469] = nil
Fire("SPELLS_CHANGED")
Advance(2)
Check("unlearned: the line goes", Mine().s1225469 == nil)
Check("the other accounts are told", #linkCalls == calls + 1, #linkCalls - calls)
Check("the others stay", Mine().i15846 ~= nil and Mine().r17187 ~= nil)
known[1225469] = true
Fire("SPELLS_CHANGED")
Advance(2)
Check("learned again: it's back", Mine().s1225469 ~= nil)
known[1225469] = nil
Fire("PLAYER_ENTERING_WORLD", true, false)
Advance(6)
Check("unlearned before login: it goes too", Mine().s1225469 == nil)
env.SlashCmdList.CRAFTTIMERS("debug")
print(failed and "FAILED" or "ok")
