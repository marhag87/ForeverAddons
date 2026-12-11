-- CombinedBagOrder MoneyTotal mock: the bag shows the gold of this realm and faction, and the
-- tooltip lists all gold with this realm and faction first. Asserts (PASS/FAIL).
local path = ...

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local frames = {}
local function NewFrame(kind, name, template)
  local f = { kind = kind, name = name, template = template, scripts = {}, events = {}, shown = true }
  setmetatable(f, { __index = function(_, method)
    if method == "SetScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "HookScript" then return function(self, s, fn) self.scripts[s] = fn end end
    if method == "RegisterEvent" then return function(self, e) self.events[e] = true end end
    if method == "IsVisible" then return function(self) return self.shown end end
    if method == "GetFrameLevel" then return function() return 3 end end
    if method == "SetPoint" then return function(self, _, rel) self.anchor = rel end end
    return function() end
  end })
  frames[#frames + 1] = f
  return f
end

local money = 1700639 -- the current character's own gold, read live
local characters = {
  ["Ada One-PvE"] = { money = 1, details = { character = "Ada One", className = "WARRIOR", realm = "PvE",
    realmNormalized = "PvE", faction = "Horde" } }, -- Syndicator's saved copy, out of date
  ["Tess Two-PvE"] = { money = 782161, details = { character = "Tess Two", className = "MAGE", realm = "PvE",
    realmNormalized = "PvE", faction = "Horde" } },
  ["Mira Three-PvE"] = { money = 50107, details = { character = "Mira Three", className = "DRUID", realm = "PvE",
    realmNormalized = "PvE", faction = "Horde" } }, -- synced from the other account
  ["Hid Four-PvE"] = { money = 990000, details = { character = "Hid Four", className = "ROGUE", realm = "PvE",
    realmNormalized = "PvE", faction = "Horde", show = { gold = false } } },
  ["Lars Five-PvE"] = { money = 120000, details = { character = "Lars Five", className = "PALADIN", realm = "PvE",
    realmNormalized = "PvE", faction = "Alliance" } },
  ["Bo Six-Other Realm"] = { money = 30000, details = { character = "Bo Six", className = "PRIEST",
    realm = "Other Realm", realmNormalized = "OtherRealm", faction = "Horde" } },
  ["Zed Seven-PvE"] = { money = 0, details = { character = "Zed Seven", className = "MAGE", realm = "PvE",
    realmNormalized = "PvE", faction = "Horde" } },
}
local current = "Ada One-PvE"

local lines = {} -- tooltip lines: { left, right }
local callbacks = {}
local shown = {}
local bar = NewFrame("Frame")
local env = setmetatable({
  CreateFrame = function(kind, name, _, template) return NewFrame(kind, name, template) end,
  ContainerFrameCombinedBags = { MoneyFrame = bar },
  Syndicator = {
    API = {
      GetCurrentCharacter = function() return current end,
      GetAllCharacters = function()
        local keys = {}
        for k in pairs(characters) do keys[#keys + 1] = k end
        table.sort(keys)
        return keys
      end,
      GetByCharacterFullName = function(key) return characters[key] end,
    },
    CallbackRegistry = { RegisterCallback = function(_, event, fn) callbacks[event] = fn end },
  },
  EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end },
  GetMoney = function() return money end,
  -- Forever: the game's realm name is no match for Syndicator's ("PvE", the ruleset).
  GetRealmName = function() return "" end,
  GetNormalizedRealmName = function() return "" end,
  UnitName = function() return "Ada One" end,
  UnitClass = function() return "Warrior", "WARRIOR" end,
  UnitFactionGroup = function() return "Horde" end,
  FACTION_HORDE = "Horde", FACTION_ALLIANCE = "Alliance",
  MoneyFrame_SetType = function(f, t) f.moneyType = t end,
  MoneyFrame_Update = function(f, m) f.shownMoney = m end,
  GetMoneyString = function(m) return tostring(m) end,
  C_ClassColor = { GetClassColor = function(class)
    return { WrapTextInColorCode = function(_, text) return "<" .. class .. ">" .. text end }
  end },
  GameTooltip = {
    SetOwner = function() lines = {} end,
    AddLine = function(_, text) lines[#lines + 1] = { text } end,
    AddDoubleLine = function(_, left, right) lines[#lines + 1] = { left, right } end,
    Show = function() end,
  },
  print = function() end,
}, { __index = function(_, k) local v = _G[k]; if v ~= nil then return v end return M end })

local chunk = assert(loadfile(path, "t", env))
chunk("CombinedBagOrder", {})

local failed = false
local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (": " .. tostring(detail))))
end

local total
for _, f in ipairs(frames) do
  if f.name == "CombinedBagOrderMoneyTotal" then total = f end
end
Check("a static small money frame on the bag's money bar", total and total.template == "SmallMoneyFrameTemplate"
  and total.moneyType == "STATIC" and total.anchor == bar and total.info.showSmallerCoins == "Backpack")

total.scripts.OnShow(total)
local realm = 1700639 + 782161 + 50107
Check("the bar: this realm and faction, own gold live, hidden and others left out", total.shownMoney == realm,
  total.shownMoney)

total.scripts.OnEnter(total)
local function Line(i) return lines[i] and table.concat(lines[i], " | ") or "nil" end
local text = {}
for i = 1, #lines do text[#text + 1] = Line(i) end
print(table.concat(text, "\n"))
Check("first line: this realm and faction with its total", Line(1) == "PvE Horde | " .. realm, Line(1))
Check("then its characters by gold, class coloured", Line(2) == "<WARRIOR>Ada One | 1700639"
  and Line(3) == "<MAGE>Tess Two | 782161" and Line(4) == "<DRUID>Mira Three | 50107", Line(2) .. " / " .. Line(4))
Check("no line for a character without gold or with gold hidden", not table.concat(text, "\n"):find("Zed Seven")
  and not table.concat(text, "\n"):find("Hid Four"))
Check("then the other faction on this realm, bigger total first", Line(6) == "PvE Alliance | 120000"
  and Line(7) == "Lars Five | 120000", Line(6))
Check("then the other realm", Line(9) == "Other Realm Horde | 30000" and Line(10) == "Bo Six | 30000", Line(9))
Check("and the total of everything last", Line(#lines) == "All characters | " .. (realm + 120000 + 30000),
  Line(#lines))

-- Gold changes: PLAYER_MONEY and a synced character's update refresh the bar.
money = 1000
for _, f in ipairs(frames) do
  if f.events.PLAYER_MONEY then f.scripts.OnEvent(f, "PLAYER_MONEY") end
end
Check("PLAYER_MONEY refreshes the bar", total.shownMoney == 1000 + 782161 + 50107, total.shownMoney)
characters["Mira Three-PvE"].money = 60000
callbacks.MailCacheUpdate(total, "Mira Three-PvE")
Check("a synced character's update refreshes it", total.shownMoney == 1000 + 782161 + 60000, total.shownMoney)

-- A character Syndicator hasn't recorded yet still counts.
characters["Ada One-PvE"] = nil
total.scripts.OnShow(total)
Check("the current character counts before Syndicator records them", total.shownMoney == 1000 + 782161 + 60000,
  total.shownMoney)

-- Only one realm and faction: no total of everything.
for key, c in pairs(characters) do
  if c.details.faction ~= "Horde" or c.details.realm ~= "PvE" then characters[key] = nil end
end
total.scripts.OnEnter(total)
Check("one group only: no separate total line", Line(#lines) ~= "nil" and not Line(#lines):find("All characters"),
  Line(#lines))

-- Long lists: a realm and faction with more than 10 characters lists 8 and "...", and a click on
-- the total lists them all until the mouse leaves.
local added = 0
local function Add(n)
  for _ = 1, n do
    added = added + 1
    characters[("Alt %d-PvE"):format(added)] = { money = 100 + added, details = { character = ("Alt %d"):format(added),
      className = "HUNTER", realm = "PvE", realmNormalized = "PvE", faction = "Horde" } }
  end
end
Add(7) -- 10 with gold on this realm and faction
total.scripts.OnEnter(total)
Check("10 characters: all listed", #lines == 11 and Line(11) ~= "...", #lines)
Add(2)
total.scripts.OnEnter(total)
-- By gold: Tess, Mira, you, then Alt 9 down to Alt 5.
Check("12 characters: 8, then ...", #lines == 10 and Line(9):find("Alt 5", 1, true) and Line(10) == "...", Line(9))
total.scripts.OnMouseUp(total, "LeftButton")
Check("a click lists all 12", #lines == 13 and Line(13):find("Alt 1 ", 1, true), Line(13))
total.scripts.OnMouseUp(total, "RightButton")
Check("a right click changes nothing", #lines == 13, #lines)
total.scripts.OnMouseUp(total, "LeftButton")
Check("a second click cuts it short again", #lines == 10 and Line(10) == "...", #lines)
total.scripts.OnMouseUp(total, "LeftButton")
total.scripts.OnLeave(total)
total.scripts.OnEnter(total)
Check("after the mouse leaves, the next hover starts short", #lines == 10, #lines)
print(failed and "FAILED" or "ok")
