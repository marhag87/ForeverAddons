-- SideCombatText.lua
--
-- The game's own scrolling combat text, moved off to the side: hits and heals on you, auras
-- gained and lost, dodges and misses, power gains, entering and leaving combat. It listens to
-- the same events as Blizzard_CombatText and follows its rules: the same messages, colours,
-- font, sizes, timings and scroll modes, and the same choices from Options > Combat. Only the
-- position differs. Blizzard's own frame is hidden while this one is on, so nothing shows twice.
--
-- Forever gives addons the event's amounts and names as secret values: they can be shown
-- (FontString:SetFormattedText takes them) but not read. Where Blizzard's code looks at one,
-- this does the nearest thing it can without looking:
--   * where Blizzard shows nothing for an amount of 0 (damage, power gains), a secret 0 still
--     takes a line, an empty one;
--   * a power gain's power type is always secret: it's taken to be your own power type, except
--     for a druid in a form, whose gains can be mana too and so show without a power name;
--   * a partial block, absorb or resist with a secret amount is always shown as partial;
--   * Low Health never shows: your health is always secret to addons.
-- Plain values are handled exactly as Blizzard does, but for one thing: a heal's [healer name]
-- shows even when the healer is you. Blizzard's code leaves your own name out, yet on Forever the
-- game's text shows it, and a secret name couldn't be compared with yours anyway.
--
-- The shift is a share of the game window: X percent of its width to the right of Blizzard's
-- spot, Y percent of its height up, so it lands in the same place whatever the window's size.
--
-- /sidetext                 status
-- /sidetext on | off        this addon's text, or Blizzard's own back
-- /sidetext offset X [Y]    move it: X% of the window's width right, Y% of its height up
--                           (default 30 15; negative goes left or down)
-- /sidetext width N         lines longer than about N letters end in "..." (default 20; 0: no cut)
-- /sidetext test            a few sample messages, to check the position

local ADDON = ...

local DEFAULT_X, DEFAULT_Y = 30, 15 -- percent of the window's width and height
local DEFAULT_LETTERS = 20 -- lines are cut past about this many letters; 0: never
local LETTER_WIDTH = 0.5   -- an average letter's width in Friz Quadrata, per unit of text height

local issecretvalue = issecretvalue or function(_) return false end
local floor, max, abs = math.floor, math.max, math.abs

-- Blizzard_CombatText's numbers, as on the Forever branch. Blizzard's own tables win once that
-- addon has loaded, so a change there carries over.
local CONSTANTS = {
  NumCombatTextLines = 20,
  MessageScrollSpeed = 1.9,
  MessageFadeOutTime = 1.3,
  MessageHeight = 25,
  CriticalHitMaxHeight = 60,
  CriticalHitMinHeight = 30,
  CriticalHitScaleTime = 0.05,
  CriticalHitShrinkTime = 0.2,
  StaggerRange = 20,
  LowHealthThreshold = 0.2,
  LowManaThreshold = 0.2,
}

local function Constants()
  local blizzard = _G.CombatTextConstants
  if type(blizzard) == "table" then return blizzard end
  return CONSTANTS
end

local DR = "floatingCombatTextDamageReduction_v2"
local DPM = "floatingCombatTextDodgeParryMiss_v2"
local AURAS = "floatingCombatTextAuras_v2"

--- One message type: colour, the Options > Combat cvar that shows it (or always shown), and
--- whether it's staggered sideways at random.
local function Type(r, g, b, cvar, staggered)
  return { r = r, g = g, b = b, cvar = cvar ~= true and cvar or nil, show = cvar == true and 1 or nil,
    isStaggered = staggered and 1 or nil }
end

-- Blizzard's CombatTextTypeInfo with the Mainline overrides (the Forever client uses those).
-- true for cvar: always shown; nil: never (Blizzard has a colour but no switch for it).
local TYPE_INFO = {
  INTERRUPT = Type(1, 1, 1),
  DAMAGE_CRIT = Type(1, 0.1, 0.1, true),
  DAMAGE = Type(1, 0.1, 0.1, true, true),
  MISS = Type(1, 0.1, 0.1, DPM, true),
  DODGE = Type(1, 0.1, 0.1, DPM, true),
  PARRY = Type(1, 0.1, 0.1, DPM, true),
  EVADE = Type(1, 0.1, 0.1, DPM, true),
  IMMUNE = Type(1, 0.1, 0.1, DPM),
  DEFLECT = Type(1, 0.1, 0.1, DPM),
  REFLECT = Type(1, 0.1, 0.1, DPM),
  RESIST = Type(1, 0.1, 0.1, DR),
  BLOCK = Type(1, 0.1, 0.1, DR),
  ABSORB = Type(1, 0.1, 0.1, DR),
  SPELL_DAMAGE = Type(0.79, 0.3, 0.85, true),
  SPELL_DAMAGE_CRIT = Type(0.79, 0.3, 0.85, true),
  SPELL_MISS = Type(1, 1, 1, DPM),
  SPELL_DODGE = Type(1, 1, 1, DPM),
  SPELL_PARRY = Type(1, 1, 1, DPM),
  SPELL_EVADE = Type(1, 1, 1, DPM),
  SPELL_IMMUNE = Type(1, 1, 1, DPM),
  SPELL_DEFLECT = Type(1, 1, 1, DPM),
  SPELL_REFLECT = Type(1, 1, 1, DPM),
  SPELL_RESIST = Type(0.79, 0.3, 0.85, DR),
  SPELL_BLOCK = Type(1, 1, 1, DR),
  SPELL_ABSORB = Type(0.79, 0.3, 0.85, DR),
  PERIODIC_HEAL = Type(0.1, 1, 0.1, true),
  ENERGIZE = Type(0.1, 0.1, 1, "floatingCombatTextEnergyGains_v2"),
  PERIODIC_ENERGIZE = Type(0.1, 0.1, 1, "floatingCombatTextPeriodicEnergyGains_v2"),
  SPELL_CAST = Type(0.1, 1, 0.1, true),
  SPELL_AURA_START = Type(0.1, 1, 0.1, AURAS),
  SPELL_AURA_START_HARMFUL = Type(1, 0.1, 0.1, AURAS),
  SPELL_AURA_END = Type(0.1, 1, 0.1, AURAS),
  SPELL_AURA_END_HARMFUL = Type(1, 0.1, 0.1, AURAS),
  SPELL_ACTIVE = Type(1, 0.82, 0, "floatingCombatTextReactives_v2"),
  FACTION = Type(0.1, 0.1, 1, "floatingCombatTextRepChanges_v2"),
  HEAL_CRIT = Type(0.1, 1, 0.1, true),
  HEAL = Type(0.1, 1, 0.1, true),
  SPELL_DISPELLED = Type(1, 1, 1),
  EXTRA_ATTACKS = Type(1, 1, 1),
  SPLIT_DAMAGE = Type(1, 1, 1, true),
  DAMAGE_SHIELD = Type(0.79, 0.3, 0.85, true),
  HONOR_GAINED = Type(0.1, 0.1, 1, "floatingCombatTextHonorGains_v2"),
  HEALTH_LOW = Type(1, 0.1, 0.1, "floatingCombatTextLowManaHealth_v2"),
  MANA_LOW = Type(1, 0.1, 0.1, "floatingCombatTextLowManaHealth_v2"),
  ENTERING_COMBAT = Type(1, 0.1, 0.1, "floatingCombatTextCombatState_v2"),
  LEAVING_COMBAT = Type(1, 0.1, 0.1, "floatingCombatTextCombatState_v2"),
  COMBO_POINTS = Type(0.1, 0.1, 1, "floatingCombatTextComboPoints_v2"),
  RUNE = Type(0.1, 0.1, 1, "floatingCombatTextEnergyGains_v2"),
  PERIODIC_HEAL_ABSORB = Type(0.1, 1, 0.1, true),
  PERIODIC_HEAL_CRIT = Type(0.1, 1, 0.1, true),
  HEAL_CRIT_ABSORB = Type(0.1, 1, 0.1, true),
  HEAL_ABSORB = Type(0.1, 1, 0.1, true),
  ABSORB_ADDED = Type(0.1, 1, 0.1, true),
}

local WHITE = { r = 1, g = 1, b = 1 }

local function TypeInfo(messageType)
  local blizzard = _G.CombatTextTypeInfo
  local info = type(blizzard) == "table" and blizzard[messageType] or nil
  if type(info) ~= "table" then info = TYPE_INFO[messageType] end
  return info
end

-- Spell misses show the same words as melee ones.
local SPELL_MISSES = {
  SPELL_MISS = "COMBAT_TEXT_MISS", SPELL_DODGE = "COMBAT_TEXT_DODGE", SPELL_PARRY = "COMBAT_TEXT_PARRY",
  SPELL_EVADE = "COMBAT_TEXT_EVADE", SPELL_IMMUNE = "COMBAT_TEXT_IMMUNE",
  SPELL_DEFLECT = "COMBAT_TEXT_DEFLECT", SPELL_REFLECT = "COMBAT_TEXT_REFLECT",
  SPELL_MISFIRE = "COMBAT_TEXT_MISFIRE",
}

-- Power gains shown as "+50 Mana", and those shown as "<3 Combo Points>".
local BASIC_POWER = { MANA = true, RAGE = true, FOCUS = true, ENERGY = true, RUNIC_POWER = true, DEMONIC_FURY = true }
local COUNTED_POWER = {
  HOLY_POWER = "HolyPower", SOUL_SHARDS = "SoulShards", CHI = "Chi", COMBO_POINTS = "ComboPoints",
  ARCANE_CHARGES = "ArcaneCharges",
}

local FONT = "CombatTextFont"

--------------------------------------------------------------------------------------------
-- Settings and state
--------------------------------------------------------------------------------------------

local db -- SideCombatTextDB: enabled, x, y, letters

local frame = CreateFrame("Frame", nil, UIParent)
frame:SetSize(10, 10)
frame:SetPoint("CENTER")
frame:SetToplevel(true)

local unit = "player"
local active = {}  -- font strings on screen, oldest first
local spare = {}   -- released font strings
local made = 0
local locations = { startX = 0, startY = 384, endX = 0, endY = 609 }
local scaleX, scaleY = 1, 1
local spacing, offsetMax, adjustment = 10, 130, 80
local xDir = 1
local scrollFunction
local fctOn = false          -- enableFloatingCombatText: Blizzard listens only while it's on
local shown = {}             -- cvar -> on
local lowHealth, lowMana

-- For /sidetext: what came in, and the last error.
local stats = { messages = 0, secret = 0, failed = 0 }
local recent = {}
local lastError

local function Print(message)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Side Combat Text:|r " .. message)
end

local function CVarOn(name)
  if shown[name] == nil then shown[name] = C_CVar.GetCVarBool(name) and true or false end
  return shown[name]
end

local function Shows(info)
  if info.cvar then return CVarOn(info.cvar) end
  return info.show and true or false
end

local function Note(err)
  stats.failed = stats.failed + 1
  lastError = tostring(err)
end

--------------------------------------------------------------------------------------------
-- Blizzard's frame
--------------------------------------------------------------------------------------------

local hooked = false

local function BlizzardFrame()
  local f = _G.CombatText
  if type(f) == "table" and type(f.Hide) == "function" and type(f.HookScript) == "function" then return f end
  return nil
end

--- Hide Blizzard's combat text while this addon's is on; show it again when turned off.
local function ApplyBlizzard()
  local f = BlizzardFrame()
  if not f or not db then return end
  if not hooked then
    hooked = true
    f:HookScript("OnShow", function(self)
      if db and db.enabled then self:Hide() end
    end)
  end
  if db.enabled then
    f:Hide()
  elseif not f:IsShown() then
    f:Show()
  end
end

--------------------------------------------------------------------------------------------
-- Scrolling (Blizzard_CombatText's layout, shifted)
--------------------------------------------------------------------------------------------

local function StandardScroll(text)
  local speed = Constants().MessageScrollSpeed
  local x = text.startX + (locations.endX - locations.startX) * text.scrollTime / speed
  local y = text.startY + (text.endY - locations.startY) * text.scrollTime / speed
  return x, y
end

local function FountainScroll(text)
  local speed = Constants().MessageScrollSpeed
  local radius = 150
  local angle = math.rad(90 * text.scrollTime / speed)
  local x = text.startX - text.xDir * (radius * (1 - math.cos(angle)))
  local y = text.startY + radius * math.sin(angle)
  return x, y
end

scrollFunction = StandardScroll

-- A font string that never shows secret text, placed where a new message starts, so its
-- edges can be read where a secret message's can't.
local probe = frame:CreateFontString(nil, "BACKGROUND")

local function FontObject()
  return _G[FONT] or _G.GameFontNormalHuge
end

--- Where a new message's top or bottom edge sits before it moves: what Blizzard reads with
--- GetTop/GetBottom off the new message itself.
local function StartEdge(top)
  probe:SetFontObject(FontObject())
  probe:SetText("0")
  probe:SetAlpha(0)
  probe:Show()
  probe:ClearAllPoints()
  probe:SetPoint("TOP", WorldFrame, "BOTTOM", locations.startX, locations.startY)
  local edge
  if top then edge = probe:GetTop() else edge = probe:GetBottom() end
  if type(edge) == "number" and not issecretvalue(edge) then return edge end
  if top then return locations.startY end
  return locations.startY - Constants().MessageHeight
end

--- A line's text height and, unless cutting is off, a width to match: a line too long for it
--- ends in "...". Hidden text (a healer's name) can't be shortened any other way: the "%.10s"
--- trick no longer works on secret strings (12.0.1, 12.0.5).
local function SetSize(text, height)
  text:SetTextHeight(height)
  local letters = (db and db.letters) or DEFAULT_LETTERS
  text:SetWidth(letters > 0 and floor(height * LETTER_WIDTH * letters) or 0)
end

local function Release(text)
  text:Hide()
  text:SetText("")
  text:ClearAllPoints()
  text.isCrit = nil
  spare[#spare + 1] = text
end

local function Acquire()
  local text = tremove(spare)
  if not text then
    if made >= Constants().NumCombatTextLines then return nil end -- Blizzard's pool is full: dropped
    made = made + 1
    text = frame:CreateFontString(nil, "BACKGROUND")
  end
  text:SetFontObject(FontObject())
  text:SetWordWrap(false) -- one line, cut with "..." when it's wider than its width
  text:SetAlpha(0)
  text:ClearAllPoints()
  text:SetPoint("TOP", WorldFrame, "BOTTOM", locations.startX, locations.startY)
  return text
end

local function ClearAnimationList()
  for _, text in ipairs(active) do
    text:SetAlpha(0)
    text:Hide()
    text:SetPoint("TOP", WorldFrame, "BOTTOM", locations.startX, locations.startY)
  end
end

local function Random(low, high)
  if fastrandom then return fastrandom(low, high) end
  return math.random(low, high)
end

--- Show one message. text: a format for SetFormattedText with n args (args[1..n]), or plain
--- text when n is 0.
local function AddMessage(fmt, n, args, r, g, b, displayType, isStaggered)
  local C = Constants()
  local text = Acquire()
  if not text then return end

  local ok, err
  if n == 0 then
    ok, err = pcall(text.SetText, text, fmt)
  else
    ok, err = pcall(text.SetFormattedText, text, fmt, unpack(args, 1, n))
  end
  if not ok then
    Note(err)
    Release(text)
    return
  end
  text:SetTextColor(r, g, b)
  text.scrollTime = 0
  text.scroll = (displayType == "crit") and StandardScroll or scrollFunction

  -- Stack under (or over) the messages already moving; past the limit, start a column to one
  -- side, alternating.
  local useAdjustment = 0
  local lowest
  if locations.startY < locations.endY then
    lowest = StartEdge(false)
    for _, other in ipairs(active) do
      if lowest >= other.yPos - 16 - spacing then lowest = other.yPos - 16 - spacing end
    end
    if lowest < locations.startY - offsetMax then
      if displayType == "crit" then
        lowest = StartEdge(false)
      else
        adjustment = -adjustment
        useAdjustment = 1
        lowest = locations.startY - offsetMax
      end
    end
  else
    lowest = StartEdge(true)
    for _, other in ipairs(active) do
      if lowest <= other.yPos + 16 + spacing then lowest = other.yPos + 16 + spacing end
    end
    if lowest > locations.startY + offsetMax then
      if displayType == "crit" then
        lowest = StartEdge(true)
      else
        adjustment = -adjustment
        useAdjustment = 1
        lowest = locations.startY + offsetMax
      end
    end
  end

  if displayType == "crit" then
    text.endY = locations.startY
    text.isCrit = true
    SetSize(text, C.CriticalHitMinHeight)
  elseif displayType == "sticky" then
    text.endY = locations.startY
    SetSize(text, C.MessageHeight)
  else
    text.endY = locations.endY
    SetSize(text, C.MessageHeight)
  end

  local stagger = 0
  if isStaggered then stagger = Random(0, C.StaggerRange) - C.StaggerRange / 2 end

  xDir = -xDir
  if useAdjustment == 1 then xDir = (adjustment > 0) and -1 or 1 end
  text.xDir = xDir
  text.startX = locations.startX + stagger + useAdjustment * adjustment
  text.startY = lowest
  text.yPos = lowest
  text:ClearAllPoints()
  text:SetPoint("TOP", WorldFrame, "BOTTOM", text.startX, lowest)
  text:SetAlpha(1)
  text:Show()
  active[#active + 1] = text
end

local function Size(region)
  local width, height = region:GetWidth(), region:GetHeight()
  if issecretvalue(width) or issecretvalue(height) or not width or not height then return 1024, 768 end
  return width, height
end

-- Blizzard scales its layout by WorldFrame's size.
local function WorldSize() return Size(WorldFrame) end

-- The window in the units the messages are placed in (this frame sits in UIParent, at its
-- scale), for the shift.
local windowWidth, windowHeight = 1024, 768
local function WindowSize() return Size(UIParent) end

--- Blizzard's UpdateDisplayedMessages: the unit, the scale, the Options > Combat switches and
--- the scroll mode; plus the shift.
local function Refresh()
  unit = (UnitHasVehicleUI and UnitHasVehicleUI("player")) and "vehicle" or "player"
  if C_CombatText and C_CombatText.SetActiveUnit then pcall(C_CombatText.SetActiveUnit, unit) end

  local width, height = WorldSize()
  scaleY, scaleX = height / 768, width / 1024
  spacing = 10 * scaleY
  offsetMax = 130 * scaleY
  adjustment = 80 * scaleX

  wipe(shown)
  fctOn = C_CVar.GetCVarBool("enableFloatingCombatText") and true or false

  windowWidth, windowHeight = WindowSize()
  local x = ((db and db.x) or DEFAULT_X) / 100 * windowWidth
  local y = ((db and db.y) or DEFAULT_Y) / 100 * windowHeight
  local mode = C_CVar.GetCVar("floatingCombatTextFloatMode_v2")
  if mode == "1" then
    scrollFunction = StandardScroll
    locations = { startX = x, startY = 384 * scaleY + y, endX = x, endY = 609 * scaleY + y }
  elseif mode == "2" then
    scrollFunction = StandardScroll
    locations = { startX = x, startY = 384 * scaleY + y, endX = x, endY = 159 * scaleY + y }
  else
    scrollFunction = FountainScroll
    locations = { startX = x, startY = 384 * scaleY + y, endX = x, endY = 609 * scaleY + y }
  end
  ClearAnimationList()
end

frame:SetScript("OnUpdate", function(_, elapsed)
  local C = Constants()
  local speed, fade = C.MessageScrollSpeed, C.MessageFadeOutTime
  -- Removing while going through the list skips the next line for that frame, so it lives a
  -- frame longer. Blizzard's loop does the same; kept so the timing matches frame for frame.
  for index, text in ipairs(active) do
    if text.scrollTime >= speed then
      Release(text)
      table.remove(active, index)
    else
      text.scrollTime = text.scrollTime + elapsed
      local x, y = text.scroll(text)
      text.yPos = y
      text:SetPoint("TOP", WorldFrame, "BOTTOM", x, y)
      if text.scrollTime >= fade then
        text:SetAlpha(max(1 - (text.scrollTime - fade) / (speed - fade), 0))
      end
      if text.isCrit then
        local low, high = C.CriticalHitMinHeight, C.CriticalHitMaxHeight
        if text.scrollTime <= C.CriticalHitScaleTime then
          SetSize(text, floor(low + (high - low) * text.scrollTime / C.CriticalHitScaleTime))
        elseif text.scrollTime <= C.CriticalHitShrinkTime then
          SetSize(text, floor(high - (high - low) * (text.scrollTime - C.CriticalHitScaleTime)
            / (C.CriticalHitShrinkTime - C.CriticalHitScaleTime)))
        else
          text.isCrit = nil
        end
      end
    end
  end

  local width, height = WorldSize()
  local ownWidth, ownHeight = WindowSize()
  if scaleY ~= height / 768 or scaleX ~= width / 1024 or ownWidth ~= windowWidth or ownHeight ~= windowHeight then
    Refresh()
  end
end)

--------------------------------------------------------------------------------------------
-- Messages (Blizzard_CombatText's OnEvent)
--------------------------------------------------------------------------------------------

--- Blizzard's "if value then": a secret value is never nil, so it counts as given.
local function Given(value)
  if issecretvalue(value) then return true end
  return value ~= nil and value ~= false
end

--- A secret amount without separators, empty when 0.
local function WrapSecret(amount, sign, suffix)
  return C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(amount), sign, suffix)
end

--- A secret amount with separators, by Blizzard's own BreakUpLargeNumbers (it takes secrets:
--- SecretArguments AllowedWhenTainted). Joined with WrapString, as secrets can't be joined
--- with "..". hideZero, where Blizzard shows nothing for 0: the amount can't be checked, so
--- TruncateWhenZero's digits ("" for 0) go in a hyperlink's hidden data, which the line
--- doesn't show: "|H1234|h-1,234|h", or "" for 0.
local function Grouped(amount, sign, suffix, hideZero)
  local wrap = C_StringUtil.WrapString
  local text = wrap(BreakUpLargeNumbers(amount), sign, suffix)
  if not hideZero then return text end
  return wrap(C_StringUtil.TruncateWhenZero(amount), "|H", wrap(text, "|h", "|h"))
end

--- A signed amount ("-1,234", "+250 Mana"): a format piece and its one argument. rawDigits
--- keeps Blizzard's plain "-"..amount, without separators; hideZero marks the messages that
--- Blizzard skips for 0. If the client can't group a secret amount, it gets no separators
--- (and is empty when 0); if it can't do even that, it's "-%d".
local function Signed(sign, amount, suffix, rawDigits, hideZero)
  suffix = suffix or ""
  if not issecretvalue(amount) then
    local digits = rawDigits and tostring(amount) or BreakUpLargeNumbers(amount)
    return "%s", sign .. digits .. suffix
  end
  local ok, text
  if not rawDigits then
    ok, text = pcall(Grouped, amount, sign, suffix, hideZero)
    if ok then return "%s", text end
  end
  ok, text = pcall(WrapSecret, amount, sign, suffix)
  if ok then return "%s", text end
  return sign .. "%d" .. (suffix:gsub("%%", "%%%%")), amount
end

--- Whether a heal shows its healer: Options > Combat > Friendly Healer Names. Yours too, as the
--- game's own text does on Forever (Blizzard's code means to leave it out).
local function HealerShown(name)
  return CVarOn("floatingCombatTextFriendlyHealers_v2") and Given(name)
end

local function PlayerPowerToken()
  local _, token = UnitPowerType("player")
  if issecretvalue(token) then return nil end
  return token
end

local function PowerColor(token, fallback)
  if GetPowerBarColor then
    local color = GetPowerBarColor(token)
    if type(color) == "table" and color.r then return color end
  end
  return fallback
end

--- The text for one message: a format, its argument count and arguments (count 0: plain text),
--- plus a changed colour or display type. nil: nothing to show.
local function Build(messageType, data, arg3, arg4, info)
  local displayType

  if messageType == "DAMAGE_CRIT" or messageType == "SPELL_DAMAGE_CRIT" then
    local f, a = Signed("-", data)
    return f, 1, { a }, info, "crit"
  elseif messageType == "DAMAGE" or messageType == "SPELL_DAMAGE" or messageType == "DAMAGE_SHIELD" then
    if not issecretvalue(data) and data == 0 then return nil end
    local f, a = Signed("-", data, nil, false, true)
    return f, 1, { a }, info
  elseif messageType == "SPELL_CAST" or messageType == "SPELL_AURA_START" or messageType == "SPELL_AURA_START_HARMFUL" then
    return "<%s>", 1, { data }, info
  elseif messageType == "SPELL_AURA_END" or messageType == "SPELL_AURA_END_HARMFUL" then
    return AURA_END, 1, { data }, info
  elseif messageType == "HEAL" or messageType == "PERIODIC_HEAL" then
    local f, a = Signed("+", arg3)
    if messageType == "HEAL" and HealerShown(data) then return f .. " [%s]", 2, { a, data }, info end
    return f, 1, { a }, info
  elseif messageType == "HEAL_ABSORB" or messageType == "PERIODIC_HEAL_ABSORB" then
    local f, a = Signed("+", arg3)
    if messageType == "HEAL_ABSORB" and HealerShown(data) then
      return f .. " [%s] " .. ABSORB_TRAILER, 3, { a, data, arg4 }, info
    end
    return f .. " " .. ABSORB_TRAILER, 2, { a, arg4 }, info
  elseif messageType == "HEAL_CRIT" or messageType == "PERIODIC_HEAL_CRIT" then
    local f, a = Signed("+", arg3)
    if HealerShown(data) then return f .. " [%s]", 2, { a, data }, info, "crit" end
    return f, 1, { a }, info, "crit"
  elseif messageType == "HEAL_CRIT_ABSORB" then
    local f, a = Signed("+", arg3)
    if HealerShown(data) then return f .. " [%s] " .. ABSORB_TRAILER, 3, { a, data, arg4 }, info, "crit" end
    return f .. " " .. ABSORB_TRAILER, 2, { a, arg4 }, info, "crit"
  elseif messageType == "ENERGIZE" or messageType == "PERIODIC_ENERGIZE" then
    local count
    if not issecretvalue(data) then
      count = tonumber(data)
      if not count or count <= 0 then return nil end -- nothing gained
    end
    local token = arg3
    if issecretvalue(token) then
      token = PlayerPowerToken()
      -- A druid in Bear or Cat Form also gains mana (Judgement of Wisdom, potions), and which
      -- it is can't be told: the amount alone, in Blizzard's energize colour.
      if token ~= "MANA" and select(2, UnitClass("player")) == "DRUID" then
        local f, a = Signed("+", data, nil, false, true)
        return f, 1, { a }, info
      end
    end
    if token and BASIC_POWER[token] then
      local f, a = Signed("+", data, " " .. tostring(_G[token] or token), false, true)
      return f, 1, { a }, PowerColor(token, info)
    elseif token and COUNTED_POWER[token] and count then
      local enum = Enum and Enum.PowerType and Enum.PowerType[COUNTED_POWER[token]]
      local have, most = UnitPower("player", enum), UnitPowerMax(unit, enum)
      if issecretvalue(have) or issecretvalue(most) or not have then return nil end
      local color = (PowerBarColor and PowerBarColor[token]) or info
      if have == most then displayType = "crit" end
      return "<%s %s>", 2, { have + count, tostring(_G[token] or token) }, color, displayType
    end
    return nil
  elseif messageType == "FACTION" then
    local change = arg3
    if not issecretvalue(change) and (tonumber(change) or 0) > 0 then change = "+" .. change end
    return "(%s %s)", 2, { data, change }, info
  elseif SPELL_MISSES[messageType] then
    return _G[SPELL_MISSES[messageType]], 0, nil, info
  elseif messageType == "BLOCK" or messageType == "SPELL_BLOCK" then
    if Given(arg3) then
      local f, a = Signed("-", data, " ", true)
      return f .. BLOCK_TRAILER, 2, { a, arg3 }, info
    end
    return COMBAT_TEXT_BLOCK, 0, nil, info
  elseif messageType == "ABSORB" or messageType == "SPELL_ABSORB" then
    if Given(arg3) and (issecretvalue(data) or (data or 0) > 0) then
      local f, a = Signed("-", data, " ", true)
      return f .. ABSORB_TRAILER, 2, { a, arg3 }, info
    end
    return COMBAT_TEXT_ABSORB, 0, nil, info
  elseif messageType == "RESIST" or messageType == "SPELL_RESIST" then
    if Given(arg3) then
      local f, a = Signed("-", data, " ", true)
      return f .. RESIST_TRAILER, 2, { a, arg3 }, info
    end
    return COMBAT_TEXT_RESIST, 0, nil, info
  elseif messageType == "HONOR_GAINED" then
    if issecretvalue(data) then
      local ok, text = pcall(WrapSecret, data, "+")
      if not ok then return nil end
      return COMBAT_TEXT_HONOR_GAINED, 1, { text }, info
    end
    local honor = tonumber(data)
    if not honor or abs(honor) < 1 then return nil end
    honor = floor(honor)
    if honor > 0 then honor = "+" .. honor end
    return COMBAT_TEXT_HONOR_GAINED, 1, { honor }, info
  elseif messageType == "SPELL_ACTIVE" then
    return "<%s>", 1, { data }, info, "crit"
  elseif messageType == "COMBO_POINTS" then
    return COMBAT_TEXT_COMBO_POINTS, 1, { data }, info
  elseif messageType == "RUNE" then
    if data == true then return COMBAT_TEXT_RUNE_DEATH, 0, nil, info end
    return nil
  elseif messageType == "ABSORB_ADDED" then
    local f, a = Signed("+", arg3, "(" .. COMBAT_TEXT_ABSORB .. ")")
    if HealerShown(data) then return f .. " [%s]", 2, { a, data }, info end
    return f, 1, { a }, info
  elseif messageType == "" then
    return nil
  end
  local message = _G["COMBAT_TEXT_" .. messageType] or _G[messageType]
  if type(message) ~= "string" then return nil end
  return message, 0, nil, info
end

local RECENT = 8

local function Remember(messageType, data, arg3, arg4)
  local secret = issecretvalue(data) or issecretvalue(arg3) or issecretvalue(arg4)
  stats.messages = stats.messages + 1
  if secret then stats.secret = stats.secret + 1 end
  table.insert(recent, 1, messageType .. (secret and " (secret)" or ""))
  recent[RECENT + 1] = nil
end

--- One combat text message, as Blizzard decides it. original: the type before a partial
--- resist, block or absorb was turned into damage. force: show it whatever the options say.
local function Show(messageType, data, arg3, arg4, force)
  local info = TypeInfo(messageType) or WHITE
  local original = messageType
  if not force and not Shows(info) then
    -- With Damage Reduction off, a partial resist, block or absorb still shows as damage;
    -- arg4 says it was a crit, which a secret can't (it counts as no).
    if info.cvar == DR and Given(arg3) then
      local crit = not issecretvalue(arg4) and arg4
      if messageType:sub(1, 5) == "SPELL" then
        messageType = crit and "SPELL_DAMAGE_CRIT" or "SPELL_DAMAGE"
      else
        messageType = crit and "DAMAGE_CRIT" or "DAMAGE"
      end
    else
      return
    end
  end
  local isStaggered = info.isStaggered

  local ok, fmt, n, args, color, displayType = pcall(Build, messageType, data, arg3, arg4, info)
  if not ok then
    Note(fmt)
    return
  end
  if type(fmt) ~= "string" then return end
  -- A partial block that turned into damage shows Blizzard's "Blocked (X)" instead.
  if messageType == "DAMAGE" and original == "BLOCK" and Given(arg3)
      and (issecretvalue(arg3) or (tonumber(arg3) or 0) > 0) then
    fmt, n, args = COMBAT_TEXT_BLOCK_REDUCED, 1, { arg3 }
  end
  color = color or info
  AddMessage(fmt, n, args, color.r, color.g, color.b, displayType, isStaggered)
end

--------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------

local handlers = {}

function handlers.COMBAT_TEXT_UPDATE(messageType)
  if type(messageType) ~= "string" then return end
  local ok, data, arg3, arg4 = pcall(C_CombatText.GetCurrentEventInfo)
  if not ok then
    Note(data)
    return
  end
  Remember(messageType, data, arg3, arg4)
  Show(messageType, data, arg3, arg4)
end

function handlers.UNIT_HEALTH(which)
  if which ~= unit then return end
  local health, most = UnitHealth(unit), UnitHealthMax(unit)
  if issecretvalue(health) or issecretvalue(most) or not most or most == 0 then return end
  if health / most <= Constants().LowHealthThreshold then
    if not lowHealth then
      lowHealth = true
      Show("HEALTH_LOW")
    end
  else
    lowHealth = nil
  end
end

function handlers.UNIT_POWER_UPDATE(which)
  if which ~= unit then return end
  local _, token = UnitPowerType(unit)
  local most, now = UnitPowerMax(unit), UnitPower(unit)
  if issecretvalue(token) or issecretvalue(most) or issecretvalue(now) then return end
  if most ~= 0 and token == "MANA" and now / most <= Constants().LowManaThreshold then
    if not lowMana then
      lowMana = true
      Show("MANA_LOW")
    end
  else
    lowMana = nil
  end
end

function handlers.PLAYER_REGEN_DISABLED() Show("ENTERING_COMBAT") end
function handlers.PLAYER_REGEN_ENABLED() Show("LEAVING_COMBAT") end

function handlers.RUNE_POWER_UPDATE(_, isEnergize)
  if not issecretvalue(isEnergize) then Show("RUNE", isEnergize) end
end

function handlers.UNIT_ENTERED_VEHICLE(which, showVehicle)
  if which ~= "player" then return end
  unit = (not issecretvalue(showVehicle) and showVehicle) and "vehicle" or "player"
  if C_CombatText and C_CombatText.SetActiveUnit then pcall(C_CombatText.SetActiveUnit, unit) end
end

function handlers.UNIT_EXITING_VEHICLE(which)
  if which ~= "player" then return end
  unit = "player"
  if C_CombatText and C_CombatText.SetActiveUnit then pcall(C_CombatText.SetActiveUnit, unit) end
end

-- Events that run whether or not text is shown.
local always = {}

function always.ADDON_LOADED(name)
  if name == ADDON then
    SideCombatTextDB = SideCombatTextDB or {}
    db = SideCombatTextDB
    if db.enabled == nil then db.enabled = true end
    db.x = db.x or DEFAULT_X
    db.y = db.y or DEFAULT_Y
    db.letters = db.letters or DEFAULT_LETTERS
    frame:SetShown(db.enabled)
    Refresh()
    ApplyBlizzard()
  elseif name == "Blizzard_CombatText" then
    ApplyBlizzard()
  end
end

function always.PLAYER_LOGIN()
  ApplyBlizzard()
end

function always.PLAYER_ENTERING_WORLD()
  Refresh()
  ApplyBlizzard()
end

function always.CVAR_UPDATE(name)
  if type(name) ~= "string" then return end
  if name == "enableFloatingCombatText" or name:find("^floatingCombatText") then Refresh() end
end

frame:SetScript("OnEvent", function(_, event, ...)
  local first = ...
  if issecretvalue(first) then return end
  if always[event] then
    always[event](...)
    return
  end
  if not db or not db.enabled or not fctOn then return end
  if not frame:IsVisible() then
    ClearAnimationList()
    return
  end
  handlers[event](...)
end)

local UNIT_EVENTS = { UNIT_HEALTH = true, UNIT_POWER_UPDATE = true }
for event in pairs(always) do
  pcall(frame.RegisterEvent, frame, event)
end
for event in pairs(handlers) do
  -- pcall: registering an event this client doesn't have raises an error.
  if UNIT_EVENTS[event] then
    pcall(frame.RegisterUnitEvent, frame, event, "player", "vehicle")
  else
    pcall(frame.RegisterEvent, frame, event)
  end
end

--------------------------------------------------------------------------------------------
-- /sidetext
--------------------------------------------------------------------------------------------

local function Samples()
  local token = PlayerPowerToken() or "MANA"
  local me = UnitName("player")
  return {
    { "DAMAGE", 123 },
    { "SPELL_AURA_START", "Lightning Shield" },
    { "HEAL", me, 245 },
    { "DAMAGE_CRIT", 456 },
    { "DODGE" },
    { "SPELL_AURA_END", "Lightning Shield" },
    { "ENERGIZE", 50, token },
    { "SPELL_AURA_START_HARMFUL", "Frost Nova" },
  }
end

local function RunTest()
  for i, sample in ipairs(Samples()) do
    C_Timer.After((i - 1) * 0.3, function()
      if db and db.enabled and frame:IsVisible() then Show(sample[1], sample[2], sample[3], sample[4], true) end
    end)
  end
end

local MODES = { ["1"] = "up", ["2"] = "down" }

--- 20 -> "20", 12.5 -> "12.5"
local function Percent(value)
  return (("%.1f"):format(value):gsub("%.0$", ""))
end

--- A percentage typed in, to one decimal; nil unless it's a number from -100 to 100.
local function ReadPercent(text)
  local value = tonumber(text)
  if not value or value ~= value or value < -100 or value > 100 then return nil end
  return floor(value * 10 + 0.5) / 10
end

local function Cut()
  if db.letters == 0 then return "Long lines aren't cut" end
  return ('Lines longer than about %d letters end in "..."'):format(db.letters)
end

local function Status()
  Print(("%s, %s%% of the window's width right and %s%% of its height up. %s. Change with /sidetext on, off, offset X [Y], width N or test.")
    :format(db.enabled and "On" or "Off (Blizzard's own text shows)", Percent(db.x), Percent(db.y), Cut()))
  local mode = C_CVar.GetCVar("floatingCombatTextFloatMode_v2")
  Print(("Scrolling Combat Text in Options > Combat: %s. Scrolling: %s.")
    :format(fctOn and "on" or "off, so nothing shows", MODES[mode] or "arc"))
  local f = BlizzardFrame()
  Print(("Blizzard's frame: %s."):format(not f and "not loaded" or f:IsShown() and "shown" or "hidden"))
  Print(("Messages: %d, %d of them with secret values; %d failed%s.")
    :format(stats.messages, stats.secret, stats.failed, lastError and (" (last: " .. lastError .. ")") or ""))
  if #recent > 0 then Print("Latest: " .. table.concat(recent, ", ") .. ".") end
end

SLASH_SIDECOMBATTEXT1 = "/sidetext"
SLASH_SIDECOMBATTEXT2 = "/sidecombattext"
SlashCmdList.SIDECOMBATTEXT = function(input)
  if not db then return end
  local command, a, b = (input or ""):lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  if command == "on" or command == "off" then
    db.enabled = (command == "on")
    frame:SetShown(db.enabled)
    ClearAnimationList()
    ApplyBlizzard()
    Print(db.enabled and "On: Blizzard's combat text is hidden and this one shows instead."
      or "Off: Blizzard's own combat text shows again.")
  elseif command == "offset" then
    if not ReadPercent(a) or (b ~= "" and not ReadPercent(b)) then
      Print("Use /sidetext offset X [Y]: percentages of the window from -100 to 100, such as /sidetext offset 30 15.")
      return
    end
    db.x = ReadPercent(a)
    db.y = ReadPercent(b) or db.y
    Refresh()
    Print(("Now %s%% of the window's width right and %s%% of its height up."):format(Percent(db.x), Percent(db.y)))
    RunTest()
  elseif command == "width" then
    local letters = tonumber(a)
    if not letters or letters ~= floor(letters) or letters < 0 or letters > 100 then
      Print("Use /sidetext width N: about how many letters fit on a line, from 0 (no cut) to 100, such as /sidetext width 20.")
      return
    end
    db.letters = letters
    Print(Cut() .. ".")
    RunTest()
  elseif command == "test" then
    if not db.enabled then
      Print("Off. Turn it on with /sidetext on.")
      return
    end
    RunTest()
  else
    Status()
  end
end
