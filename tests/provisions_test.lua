-- Provisions mock: the set, what's on you, learning, shopping, reminders and
-- both windows. Run without Upkeep and Syndicator, with either, and with both.
-- Asserts (PASS/FAIL).
local dir, mode = ...
local withUpkeep = mode == "upkeep" or mode == "both"
local withSyndicator = mode == "syndicator" or mode == "both"

local clock, wall, combat = 1000, 1000000, false
local instance = "none"
local frames = {}

-- Items: name, spell, class, subclass, bind.
local ITEMS = {
  [1] = { "Blue Elixir", 101, 0, 2, 0 }, [2] = { "Red Elixir", 102, 0, 2, 0 }, [3] = { "Stew", 103, 0, 5, 0 },
  [4] = { "Sharp Stone", 104, 0, 6, 0 }, [5] = { "Mana Potion", 105, 0, 1, 0 }, [6] = { "Bound Rune", 106, 0, 8, 1 },
  [7] = { "Traded Rune", 107, 0, 8, 0 }, [8] = { "Green Elixir", 108, 0, 2, 0 }, [9] = { "White Elixir", 109, 0, 2, 0 },
  [10] = { "Grey Elixir", 110, 0, 2, 0 }, [11] = { "Odd Trinket Dust", 111, 0, 8, 0 },
  [8410] = { "R.O.I.D.S.", 10667, 0, 8, 1 }, [8412] = { "Ground Scorpok Assay", 10669, 0, 8, 1 },
  [8391] = { "Jowl", nil, 12, 0, 0 }, [8392] = { "Lung", nil, 12, 0, 0 }, [8393] = { "Pincer", nil, 12, 0, 0 },
  [8396] = { "Gizzard", nil, 12, 0, 0 }, [13452] = { "Elixir of the Mongoose", 17538, 0, 2, 0 },
  [900] = { "Two-Hander", nil, 2, 1, 1 }, [901] = { "Dagger", nil, 2, 15, 1 },
}
local bags, bank, cooldown = {}, {}, {}
local auras, hidden = {}, false
local shownBuffs -- how many the buff frame shows, when it's not all of auras
local equipped, enchant = { [16] = 900 }, {}
local inbox = {}
local cursorItem, cursorX, cursorY
local menu

local SECRET = {}

local methods = {}
local function NewFrame(kind, name, parent, template)
  local f = { kind = kind, name = name, parent = parent, template = template, scripts = {}, points = {}, shown = true,
    text = "", events = {} }
  setmetatable(f, { __index = function(_, k)
    if methods[k] then return methods[k] end
    if k == "TitleContainer" then
      local t = NewFrame("Frame")
      rawset(t, "TitleText", NewFrame("FontString"))
      return t
    end
    if type(k) == "string" and k:match("^%u") then return function() end end
  end })
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
function methods:SetScript(s, fn) self.scripts[s] = fn end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:RegisterUnitEvent(e) self.events[e] = true end
function methods:UnregisterEvent(e) self.events[e] = nil end
function methods:CreateTexture() return NewFrame("Texture", nil, self) end
function methods:CreateFontString() return NewFrame("FontString", nil, self) end
function methods:SetText(t) self.text = tostring(t) end
function methods:GetText() return self.text end
function methods:SetTexture(t) self.texture = t end
function methods:ClearAllPoints() self.points = {} end
function methods:SetPoint(point, ...) self.points[point] = { ... } end
function methods:SetHeight(h) self.height = h end
function methods:SetWidth(w) self.width = w end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:GetWidth() return self.width or 140 end
function methods:GetHeight() return self.height or 768 end
function methods:SetScale(s) self.scale = s end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:GetFrameLevel() return 1 end
function methods:GetTop() return 700 end
function methods:GetCenter() return 100, 100 end
function methods:GetPoint() return "CENTER", nil, "CENTER", 5, 6 end
function methods:HasFocus() return self.focus == true end
function methods:SetFocus() self.focus = true; self.scripts.OnEditFocusGained(self) end
function methods:ClearFocus()
  if self.focus then
    self.focus = false
    self.scripts.OnEditFocusLost(self)
  end
end
function methods:Show()
  if not self.shown then self.shown = true end
end
function methods:Hide()
  if self.shown then
    self.shown = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
  end
end
function methods:SetShown(on) if on then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown end

local function Bagged(id, withBank) return (bags[id] or 0) + (withBank and bank[id] or 0) end

local env = {
  CreateFrame = NewFrame,
  UIParent = NewFrame("Frame"), Minimap = NewFrame("Frame"), GameTooltip = NewFrame("GameTooltip"),
  UISpecialFrames = {}, SlashCmdList = {},
  Enum = { ItemClass = { Consumable = 0, Weapon = 2 } },
  GetTime = function() return clock end,
  time = function() return wall end,
  InCombatLockdown = function() return combat end,
  UnitAffectingCombat = function() return combat end,
  BuffFrame = {
    IsVisible = function() return true end,
    IsExpanded = function() return true end,
    AuraContainer = { GetChildren = function()
      local out = {}
      for i = 1, shownBuffs or #auras do out[i] = { auraType = "Buff", IsShown = function() return true end } end
      return table.unpack(out)
    end },
  },
  UnitIsDeadOrGhost = function() return false end,
  IsInInstance = function() return instance ~= "none", instance end,
  issecretvalue = function(v) return v == SECRET end,
  GetInventoryItemID = function(_, slot) return equipped[slot] end,
  C_Item = {
    GetItemCount = Bagged,
    GetItemNameByID = function(id) return ITEMS[id] and ITEMS[id][1] end,
    GetItemIconByID = function(id) return "icon" .. id end,
    RequestLoadItemDataByID = function() end,
    GetItemSpell = function(id) if ITEMS[id] and ITEMS[id][2] then return "Use", ITEMS[id][2] end end,
    GetItemInfoInstant = function(id)
      local i = ITEMS[id]
      if i then return id, "", "", "", 1, i[3], i[4] end
    end,
    GetItemInfo = function(id)
      local i = ITEMS[id]
      if i then return i[1], "link" .. id, 1, 1, 1, "", "", 20, "", 1, 1, i[3], i[4], i[5] end
    end,
    GetItemCooldown = function(id) local c = cooldown[id]; return c and c[1] or 0, c and c[2] or 0, true end,
  },
  C_UnitAuras = { GetAuraDataByIndex = function(_, i)
    local a = auras[i]
    if a and (hidden or combat) then
      return { spellId = SECRET, expirationTime = SECRET, duration = SECRET, sourceUnit = SECRET }
    end
    return a
  end },
  C_TooltipInfo = { GetInventoryItem = function(_, slot)
    local out = { { leftText = "Weapon" } }
    for name, left in pairs(enchant[slot] or {}) do
      out[#out + 1] = { leftText = ("%s (%d min)"):format(name, math.floor((left - clock) / 60)) }
    end
    return { lines = out }
  end },
  C_AuctionHouse = {
    ConfirmCommoditiesPurchase = function() end, PlaceBid = function() end,
    GetAuctionInfoByID = function() return { itemKey = { itemID = 8 } } end,
  },
  hooksecurefunc = function(t, k, fn)
    local old = t[k]
    t[k] = function(...) old(...) fn(...) end
  end,
  GetInboxNumItems = function() return #inbox end,
  GetInboxHeaderInfo = function(i) return nil, nil, nil, nil, 0, inbox[i].cod or 0 end,
  GetInboxItem = function(i, k) if k == 1 then return "x", inbox[i].id, 1, inbox[i].n end end,
  GetCursorInfo = function() if cursorItem then return "item", cursorItem end end,
  ClearCursor = function() cursorItem = nil end,
  GetCursorPosition = function() return cursorX or 0, cursorY or 0 end,
  IsModifiedClick = function() return false end,
  HandleModifiedItemClick = function() return true end,
  ChatFrameUtil = { InsertLink = function() end },
  MenuUtil = { CreateContextMenu = function(_, fill)
    local function Root()
      return {
        CreateTitle = function() end,
        CreateRadio = function(_, text, is, set, data)
          menu[text] = { is = function() return is(data) end, click = function() set(data) end }
        end,
        CreateButton = function(_, text, fn) menu[text] = { click = fn }; return Root() end,
      }
    end
    menu = {}
    fill(nil, Root())
  end },
  print = function() end,
  unpack = table.unpack,
}
env.Minimap.width = 140
math.atan2 = math.atan2 or math.atan
setmetatable(env, { __index = function(_, k)
  local v = _G[k]
  if v == nil and k ~= "Upkeep" and k ~= "Syndicator" and not tostring(k):match("^Provisions") and k ~= "AuctionHouseFrame"
    and k ~= "ATTACHMENTS_MAX_RECEIVE" and k ~= "GameFontHighlightSmall" then
    error("unknown global " .. tostring(k), 2)
  end
  return v
end })

local reminders = {}
if withUpkeep then
  env.Upkeep = {
    AddReminder = function(id, info)
      if combat then error("a reminder in combat") end
      reminders[id] = info
    end,
    RemoveReminder = function(id) reminders[id] = nil end,
  }
end
local synMail, alts = {}, {}
if withSyndicator then
  env.Syndicator = { API = {
    IsReady = function() return true end,
    GetCurrentCharacter = function() return "Alpha One-Realm" end,
    GetByCharacterFullName = function() return { mail = synMail } end,
    GetInventoryInfoByItemID = function(id)
      return { characters = {
        { character = "Alpha One", realmNormalized = "Realm", bags = 50, bank = 0, mail = 0 },
        { character = "Rider Two", realmNormalized = "Realm", bags = alts[id] or 0, bank = 0, mail = 0 },
      } }
    end,
  } }
end

local ns = {}
for _, file in ipairs({ "Set.lua", "Windows.lua", "Minimap.lua" }) do
  assert(loadfile(dir .. "/" .. file, "t", env))("Provisions", ns)
end

local function Fire(event, ...)
  for _, f in ipairs(frames) do
    if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
local function Tick(seconds)
  clock, wall = clock + (seconds or 1), wall + (seconds or 1)
  Fire("UNIT_AURA", "player")
  for i = 1, #frames do
    local f = frames[i]
    if f.scripts.OnUpdate and f.shown then f.scripts.OnUpdate(f, 1) end
  end
end
local function Aura(spell, left, length, src)
  return { spellId = spell, expirationTime = clock + left, duration = length or left, sourceUnit = src or "player" }
end
local casts = 0
local function Use(id)
  casts = casts + 1
  Fire("UNIT_SPELLCAST_SENT", "player", nil, "guid" .. casts, ITEMS[id][2])
  Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid" .. casts, ITEMS[id][2])
end
local function State(id)
  local state, ends = ns.State(ns.Find(id))
  return tostring(state) .. (ends and " " .. math.floor(ends - clock + 0.5) or "")
end
local function Order(kind)
  local out = {}
  for _, line in ipairs(ns.Section(kind)) do out[#out + 1] = table.concat(line.items, "/") end
  return table.concat(out, " ")
end
local function Buy()
  local out = {}
  for _, r in ipairs(ns.ToBuy()) do
    out[#out + 1] = r.need .. "x" .. table.concat(r.ids, "/") .. (r.farm and "!" or "")
      .. (r.bank > 0 and "b" .. r.bank or "") .. (r.alts > 0 and "a" .. r.alts or "")
  end
  return table.concat(out, " ")
end
local function Reminded()
  local out = {}
  for _, r in pairs(reminders) do out[#out + 1] = r end
  table.sort(out, function(a, b) return a.order < b.order end)
  for i, r in ipairs(out) do out[i] = r.item .. (r.expires and "~" or "") end
  return table.concat(out, " ")
end
local failed = false
local function Check(label, got, want)
  if got ~= want then failed = true end
  print((got == want and "PASS " or "FAIL ") .. label
    .. (got == want and "" or (": got [" .. tostring(got) .. "], want [" .. tostring(want) .. "]")))
end
local function CheckReminders(label, want)
  Check(label, Reminded(), withUpkeep and want or "")
end
local function Slash(text) env.SlashCmdList.PROVISIONS(text) end

Fire("ADDON_LOADED", "Provisions")
Fire("PLAYER_ENTERING_WORLD")
Tick()
Check("the set starts empty", #ns.Lines(), 0)

-- Adding.
bags[1] = 3
Slash("add 1x4 |cffffffff|Hitem:2::::|h[Red Elixir]|h|r|cffffffff|Hitem:3::::|h[Stew]|h|r|cnIQ1:|Hitem:4::::|h[Sharp Stone]|h|rx6 77 abc")
Slash("add 6/7x10 5")
Check("ids and links, kinds by item type", Order("buff") .. " | " .. Order("carry"), "1 2 3 4 6/7 | 5")
Check("amounts", ns.Find(1).bring .. ns.Find(2).bring .. ns.Find(4).bring .. ns.Find(6).bring, "41610")
Slash("carry 6")
Check("an item already there only changes kind", Order("carry") .. ns.Find(7).bring, "6/7 510")
Check("unknown ids are turned down", #select(2, ns.Parse("77 abc 1/77")), 3)

-- Order.
ns.Move(ns.Find(4), "buff", 1)
Check("moved to the top", Order("buff"), "4 1 2 3")
ns.Move(ns.Find(4), "buff", 5)
Check("moved to the end", Order("buff"), "1 2 3 4")
ns.Move(ns.Find(1), "buff", 3)
Check("moved down", Order("buff"), "2 1 3 4")
ns.Move(ns.Find(1), "buff", 1)
ns.Move(ns.Find(2), "carry", 1)
Check("moved to carry only", Order("buff") .. " | " .. Order("carry"), "1 3 4 | 2 6/7 5")
ns.Move(ns.Find(2), "buff", 2)

-- On you.
auras = { Aura(101, 1500, 1800) }
Tick()
Check("an item's own spell is its buff", State(1), "up 1499")
Check("missing", State(2), "missing")
Tick(950)
Check("low at 10 minutes", State(1), "low 549")
ns.SetLow(ns.Find(1), 300)
Check("low is a choice per line", State(1), "up 549")
ns.SetLow(ns.Find(1), nil)
auras = { Aura(101, 200, 600) }
Tick()
Check("a third of a short buff", State(1), "low 199")
auras = { Aura(101, 250, 600) }
Tick()
Check("not low before that", State(1), "up 249")
hidden = true
Tick(10)
Check("hidden auras leave the last reading", State(1), "up 239")
auras, hidden, shownBuffs = {}, false, 1
Tick()
Check("so do ones held back", State(1), "up 238")
shownBuffs = nil
Tick()
Check("gone once they can be read", State(1), "missing")

-- Learning food: eating is a short aura of the item's spell, the buff comes later.
bags[3] = 5
Use(3)
auras = { Aura(103, 30) }
Tick(5)
Check("eating isn't the buff", State(3), "missing")
auras = { Aura(103, 20, 30), Aura(500, 3600, 3600, "party1"), Aura(501, 900, 900) }
Tick(10)
Check("someone else's buff could not be it", State(3), "up 890")
-- Learnt from the cast above: 501 was new and yours. A stone goes on the weapon.
bags[4] = 6
enchant[16] = { ["Windfury 4"] = clock + 3000 }
Tick()
Check("a stone needs its enchant", State(4), "missing")
Use(4)
enchant[16]["Weighted +8"] = clock + 1800
Tick()
Check("the new enchant is the stone's", State(4):match("^%a+"), "up")
equipped[17] = 901
Tick()
Check("an off-hand weapon needs it too", State(4), "missing")
enchant[17] = { ["Weighted +8"] = clock + 1200 }
Tick()
Check("and the first to end counts", State(4), "up 1140")
equipped[17], enchant[17] = nil, nil
-- Something without a buff.
ns.Add({ 11 }, "buff", 1)
bags[11] = 1
Tick()
Use(11)
Tick(20)
Check("no verdict yet", State(11), "missing")
Tick(30)
Check("nothing came of it", State(11), "none")
ns.Remove(ns.Find(11))
-- A buff you cast yourself meanwhile isn't an item's.
ns.Add({ 9 }, "buff", 1)
Tick()
Use(9)
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "other", 700)
auras = { Aura(700, 600), Aura(501, 600) }
Tick()
Check("your own spell isn't it", State(9), "missing")
auras[3] = Aura(702, 900)
Tick()
Check("the next one is", State(9), "up 899")
ns.Remove(ns.Find(9))

-- Shopping.
bags = { [1] = 3, [3] = 5, [4] = 6, [7] = 2 }
bank = { [1] = 2 }
alts = { [5] = 9 }
Fire("BAG_UPDATE_DELAYED")
Check("still to buy", Buy(), withSyndicator and "1x1b2 1x2 8x7 1x5a9" or "1x1b2 1x2 8x7 1x5")
env.C_AuctionHouse.ConfirmCommoditiesPurchase(7, 5)
if withSyndicator then synMail = { { itemID = 7, itemCount = 5 } } end
Check("not before it goes through", Buy():match("%d+x7"), withSyndicator and "3x7" or "8x7")
Fire("COMMODITY_PURCHASE_SUCCEEDED")
Check("bought and in the mail", Buy():match("%d+x7"), "3x7")
env.C_AuctionHouse.ConfirmCommoditiesPurchase(7, 3)
if withSyndicator then synMail[2] = { itemID = 7, itemCount = 3 } end
Fire("COMMODITY_PURCHASE_SUCCEEDED")
Check("off the list", Buy():match("%d+x7"), nil)
inbox = { { id = 7, n = 5 }, { id = 7, n = 9, cod = 100 } }
if withSyndicator then synMail = { { itemID = 7, itemCount = 5 } } end
Fire("MAIL_INBOX_UPDATE")
Check("the mailbox has the last word", Buy():match("%d+x7"), "3x7")
inbox, synMail = {}, {}
Fire("MAIL_INBOX_UPDATE")
ns.SetBring(ns.Find(7), 0)
Check("0 to bring buys nothing", Buy():match("%d+x7"), nil)
ns.Add({ 8 }, "buff", 1)
env.C_AuctionHouse.PlaceBid(55)
if withSyndicator then synMail = { { itemID = 8, itemCount = 1 } } end
Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 55)
Check("a single auction counts too", Buy():match("%d+x8"), nil)
ns.Remove(ns.Find(8))
ns.Add({ 6 }, "carry", 1) -- the pair keeps its place; 6 alone can't be bought
ns.RemoveItem(ns.Find(7), 7)
Check("what can't be bought comes last", Buy():match("%S+$"), withSyndicator and "1x6!" or "1x6!")

-- Hand-ins: the parts, shared between two.
for _, l in ipairs({ 1, 2, 3, 4, 5, 6 }) do ns.Remove(ns.Find(l)) end
bags, bank, alts = {}, {}, {}
ns.Add({ 8410 }, "buff", 2)
Check("parts for two", Buy(), "6x8391 4x8392 2x8393")
ns.Add({ 8412 }, "buff", 1)
Check("shared parts add up", Buy(), "6x8391 5x8392 5x8393 2x8396")
bags = { [8410] = 1, [8391] = 3, [8392] = 2, [8393] = 1 }
Check("one held and parts for one", ns.Have(ns.Find(8410)), 2)
Check("only what's short", Buy(), "1x8392 3x8393 2x8396")

-- Reminders.
ns.Remove(ns.Find(8412))
bags = { [8410] = 1, [1] = 2, [2] = 2, [3] = 2, [4] = 2, [5] = 2, [9] = 1, [10] = 1, [8] = 1, [8412] = 1 }
auras, enchant = {}, { [16] = {} }
Slash("add 1 2 3 4 9 10 5")
Tick()
CheckReminders("nothing outside raids", "")
instance = "raid"
Fire("PLAYER_ENTERING_WORLD")
Tick()
CheckReminders("the first five", "8410 1 2 3 4")
auras = { Aura(101, 1700, 1800), Aura(102, 400, 1800) }
Tick()
CheckReminders("the next moves up, one low sweeps", "8410 2~ 3 4 9")
if withUpkeep then
  local low = reminders["Provisions.2"]
  Check("the sweep runs over the warning", low.duration .. " " .. low.expires - clock, "600 399")
  Check("hidden in combat, unlit", tostring(low.combat) .. tostring(low.glow), "falsefalse")
  Check("a stone picks the weapon", reminders["Provisions.4"].click.macrotext1, "/use item:4\n/use 16")
  Check("an elixir is used", reminders["Provisions.3"].click.item, "item:3")
end
bags[2] = 0
cooldown[3] = { clock, 60 }
Tick()
CheckReminders("not without one, nor on cooldown", "8410 4 9 10")
ns.Add({ 8412 }, "buff", 1)
auras[3] = Aura(10669, 3000, 3600)
Tick()
CheckReminders("only one of the five at a time", "4 9 10")
ns.Move(ns.Find(10), "buff", 1)
Tick()
CheckReminders("in the order of the set", "10 4 9")
combat = true
Tick()
combat = false
ns.AddAlternative(ns.Find(9), 8)
bags[9] = 0
Tick()
CheckReminders("the other choice is used", "10 4 8")
instance = "none"
Fire("PLAYER_ENTERING_WORLD")
Tick()
CheckReminders("gone after the raid", "")
Slash("remind always")
Tick()
CheckReminders("unless asked for", "10 4 8")
Slash("remind raid")

bags[1], bags[5] = 3, 8
instance = "raid"
Fire("PLAYER_ENTERING_WORLD")

-- The set window.
Slash("")
local set = _G.ProvisionsFrame
local function Rows(window)
  local out = {}
  for _, f in ipairs(frames) do
    if f.parent == window and f.kind == "Button" and f.shown and rawget(f, "name") and rawget(f, "icon") then out[#out + 1] = f end
  end
  table.sort(out, function(a, b) return a.points.TOPLEFT[4] > b.points.TOPLEFT[4] end)
  return out
end
local rows = Rows(set)
Check("a row per line", #rows, #ns.Lines())
Check("in order", rows[1].name.text .. ", " .. rows[#rows].name.text, "Grey Elixir, Mana Potion")
Check("alternatives share a row", rows[7].name.text, "White Elixir or Green Elixir")
rows[1].scripts.OnEnter(rows[1])
rows[1].box:SetFocus()
rows[1].box:SetText("7")
rows[1].box:ClearFocus()
Check("typing an amount", ns.Find(10).bring, 7)
rows[1].box:SetFocus()
rows[1].box:SetText("9")
rows[1].box.scripts.OnEscapePressed(rows[1].box)
Check("Escape leaves it", ns.Find(10).bring, 7)

-- Drag the first row below the third: depth = 700 - cursor.
local function DragTo(row, depth)
  row.scripts.OnDragStart(row)
  cursorX, cursorY = 50, 700 - depth
  Tick()
  row.scripts.OnDragStop(row)
  Tick()
end
local before = Order("buff")
DragTo(rows[1], -rows[3].points.TOPLEFT[4] + 20)
Check("dragged down", Order("buff"), "8410 1 10 2 3 4 9/8 8412")
DragTo(Rows(set)[3], 0)
Check("dragged to the top", Order("buff"), before)
DragTo(Rows(set)[1], 600)
Check("dragged to carry only", Order("carry"), "5 10")
DragTo(Rows(set)[#rows], 0)
Check("and back", Order("buff") .. " | " .. Order("carry"), before .. " | 5")

cursorItem = 7
Rows(set)[#rows].scripts.OnReceiveDrag(Rows(set)[#rows])
Check("dropping an item on a line makes a choice of it", Order("carry"), "5/7")
cursorItem = 6
set.scripts.OnReceiveDrag(set)
Check("dropping one elsewhere adds a line", Order("buff"):match("%S+$"), "6")
Tick()

rows = Rows(set)
Check("an x on every row", tostring(rows[2].x.shown) .. tostring(rows[3].x.shown), "truetrue")
rows[2].x.scripts.OnClick(rows[2].x)
Tick()
Check("removed", ns.Find(8410), nil)
Check("with an undo", set.undone.text .. tostring(set.undo.shown), "Removed R.O.I.D.S.true")
set.undo.scripts.OnClick(set.undo)
Tick()
Check("undone, in its old place", Order("buff"), before .. " 6")
Check("no more to undo", set.undo.shown, false)
rows = Rows(set)
rows[7].scripts.OnClick(rows[7], "RightButton")
menu["Take off Green Elixir"].click()
Check("menu: a choice taken off", ns.Find(8), nil)
menu["5 min"].click()
Check("menu: when to remind", ns.Find(9).low .. tostring(menu["5 min"].is()), "300true")
menu["Default (10 min)"].click()
Check("menu: back to the default", ns.Find(9).low, nil)
menu["Remove"].click()
Check("menu: remove", ns.Find(9), nil)
Slash("")
Check("closed", set.shown, false)
Slash("")
Tick()
Check("closing drops the undo", set.undo.shown, false)
set.add.focus = true
env.ChatFrameUtil.InsertLink("|cffffffff|Hitem:13452::::|h[Elixir of the Mongoose]|h|r")
set.add.focus = nil

-- The shopping window, and the auction house search.
for i = #ns.Lines(), 1, -1 do ns.Remove(ns.Lines()[i]) end
bags = {}
synMail = {}
inbox = {}
Fire("MAIL_INBOX_UPDATE")
ns.Add({ 1, 2 }, "buff", 3)
ns.Add({ 6 }, "carry", 1)
Slash("shop")
Tick()
local shop = _G.ProvisionsShoppingFrame
rows = Rows(shop)
Check("the list", #rows .. " " .. rows[1].name.text .. " " .. rows[1].need.text, "2 Blue Elixir or Red Elixir 3")
Check("what can't be bought is set apart", shop.farm.shown, true)
rows[1].scripts.OnClick(rows[1], "LeftButton") -- no auction house: nothing happens
local typed, category, searched = nil, 1, 0
env.AuctionHouseFrame = {
  IsShown = function() return true end,
  GetCategoriesList = function() return { SetSelectedCategory = function(_, c) category = c end } end,
  SearchBar = { SetSearchText = function(_, t) typed = t end, StartSearch = function() searched = searched + 1 end },
}
rows[1].scripts.OnClick(rows[1], "LeftButton")
Check("a click searches", typed .. searched .. tostring(category), "Blue Elixir1nil")
rows[1].scripts.OnClick(rows[1], "RightButton")
Check("a right click searches the other", typed .. searched, "Red Elixir2")
rows[2].scripts.OnClick(rows[2], "LeftButton")
Check("not for what can't be bought", searched, 2)
rows[1].scripts.OnEnter(rows[1])
local lines = Rows(set)
lines[1].scripts.OnClick(lines[1], "LeftButton")
Check("a click in the set searches too", typed .. searched, "Blue Elixir3")
lines[2].scripts.OnClick(lines[2], "LeftButton")
lines[1].scripts.OnClick(lines[1], "RightButton")
Check("not for what can't be bought, nor with a right click", searched, 3)
bags[1], bags[6] = 3, 1
Fire("BAG_UPDATE_DELAYED")
Tick()
Check("tall enough for its border when empty", shop.height, 110)
Check("empty once it's all there", #Rows(shop) .. tostring(shop.empty.shown), "0true")

-- The minimap icon.
local icon = _G.ProvisionsMinimapButton
Check("the icon shows", icon.shown, true)
icon.scripts.OnEnter(icon)
icon.scripts.OnClick(icon, "RightButton")
Check("right click: shopping list", shop.shown, false)
icon.scripts.OnClick(icon, "LeftButton")
Check("left click: your set", set.shown, false)
Slash("minimap")
Check("hidden by command", icon.shown, false)
Slash("help")

print(failed and "FAILED" or "ok")
