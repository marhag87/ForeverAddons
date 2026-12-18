-- ComboPlate.lua
--
-- Your combo points on your target's nameplate: the game's own combo point gems in a row
-- just above the mob's name, clear of the cast bar under the health bar and of the crowd
-- control timers right of it. They show what the ring round the target portrait shows
-- (Forever keeps combo points on the target, Classic style), but only the lit gems: each
-- appears with the slash animation as you build its point, left to right, and empty
-- places show nothing.
--
-- Forever's own UI has no nameplate combo points: its rogue and druid nameplate bars are
-- left out of Forever ("camelot" in Blizzard_NamePlates.toc), and retail only ever put
-- class resources on your own nameplate.
--
-- Hidden values: GetComboPoints is documented as able to return a secret value. A secret
-- count can't be compared, so the gems can't be shown one by one. Then the gems are hidden
-- and each place gets two bars drawn with a lit gem's art, its rim and its red stone, fed
-- the hidden count: their range is i-1 to i, so they're full (the gem shows) once you have
-- i points and empty (nothing shows) below that. No animation then. /comboplate says
-- which way it last read them.

local MAX_POINTS = 5
local SCALE = 0.48          -- the gems' size: 80% of the target portrait ring's 0.6
local POINT_SIZE = 20       -- RogueComboPointTemplate's size
local SPACING = 4           -- between neighbouring gems, as in Blizzard's bar
local GAP = 2               -- between the mob's name and the row, in plate units
local NO_NAME_GAP = 14      -- above the health bar, for a plate without a name
local GEM_ATLAS = "uf-roguecp-bg" -- a lit gem's rim, which also gives the gem's size
local LIT_ATLAS = "uf-roguecp-icon-red" -- a lit gem's red stone
local CAT_FORM = 1          -- GetShapeshiftFormID() in Cat Form

local GetNamePlateForUnit = C_NamePlate.GetNamePlateForUnit
local issecretvalue = issecretvalue or function(_) return false end
local COMBO_POINTS = Enum.PowerType.ComboPoints
local min = math.min

local function Print(message)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Combo Plate:|r " .. message)
end

--- value if it's a plain value addons may use, otherwise nil.
local function Plain(value)
  if issecretvalue(value) then return nil end
  return value
end

local gems         -- the frame holding the gems, made when first needed
local currentPlate -- the nameplate the gems are attached to
local status = { points = "not read yet", seenHidden = false, seenPlain = false }

--------------------------------------------------------------------------------------------
-- The gems
--------------------------------------------------------------------------------------------

--- A bar for a hidden count, over gem place i, drawn with one piece of a lit gem's art at
--- the art's own size: full from i points, empty below.
local function NewGemBar(point, i, atlasName)
  local atlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlasName)
  local bar = CreateFrame("StatusBar", nil, gems)
  bar:SetPoint("CENTER", point, "CENTER")
  bar:SetSize(atlas and atlas.width or 16, atlas and atlas.height or 16)
  bar:SetStatusBarTexture(atlasName)
  bar:SetMinMaxValues(i - 1, i)
  bar:SetValue(i - 1)
  bar:Hide()
  return bar
end

local function CreateGems()
  gems = CreateFrame("Frame")
  gems:SetScale(SCALE)
  gems:SetHeight(POINT_SIZE) -- Update sets the width
  gems:Hide()
  gems.points, gems.rims, gems.bars = {}, {}, {}
  for i = 1, MAX_POINTS do
    -- The template is the gem from the target portrait's ring, with its animations.
    local point = CreateFrame("Frame", nil, gems, "RogueComboPointTemplate")
    point:SetPoint("LEFT", gems, "LEFT", (i - 1) * (POINT_SIZE + SPACING), 0)
    point:Setup()
    point:SetActiveNoAnimation(false)
    point:Hide()
    gems.points[i] = point
    gems.rims[i] = NewGemBar(point, i, GEM_ATLAS)
    gems.bars[i] = NewGemBar(point, i, LIT_ATLAS)
  end
end

--- Light a gem or put it out. The animated way looks up Blizzard's shared transition table,
--- filling it in on first use. The ring round the target portrait fills it in at login; if
--- it hasn't, go without animation, so this addon never writes into Blizzard's table.
local function SetLit(point, lit, instant)
  if instant or not (RogueComboPointTransitions and RogueComboPointTransitions.transitions) then
    point:SetActiveNoAnimation(lit)
  else
    point:SetActive(lit)
  end
end

local function Detach()
  gems:Hide()
  gems:ClearAllPoints()
  gems:SetParent(nil)
  currentPlate = nil
end

--- The plate's health bar, or the nearest thing to it.
local function HealthBar(plate)
  local unitFrame = plate.UnitFrame
  if not unitFrame then return plate end
  local container = unitFrame.HealthBarsContainer
  return unitFrame.healthBar or (container and container.healthBar) or container or unitFrame
end

--- Hang the row on a nameplate, centred just above the mob's name. Offsets are in the
--- row's own (scaled) units, so plate units are divided by the scale.
local function Attach(plate)
  gems:SetParent(plate)
  local level = plate:GetFrameLevel() + 20
  gems:SetFrameLevel(level)
  for i = 1, MAX_POINTS do
    -- Gems, then a hidden count's rims, then its stones over them.
    gems.points[i]:SetFrameLevel(level + 1)
    gems.rims[i]:SetFrameLevel(level + 2)
    gems.bars[i]:SetFrameLevel(level + 3)
  end
  gems:ClearAllPoints()
  local name = plate.UnitFrame and plate.UnitFrame.name
  if name then
    gems:SetPoint("BOTTOM", name, "TOP", 0, GAP / SCALE)
  else
    gems:SetPoint("BOTTOM", HealthBar(plate), "TOP", 0, NO_NAME_GAP / SCALE)
  end
  currentPlate = plate
end

--- Put gem i out and hide it, so it shows the slash animation again when it next lights.
local function PutOut(i)
  local point = gems.points[i]
  SetLit(point, false, true)
  point:Hide()
end

--- Hide the bars for a hidden count over gem place i, or feed them the count and show them.
local function ShowBars(i, count)
  local rim, bar = gems.rims[i], gems.bars[i]
  if count == nil then
    rim:Hide()
    bar:Hide()
    return
  end
  rim:SetValue(count)
  bar:SetValue(count)
  rim:Show()
  bar:Show()
end

--- Put every gem out and hide them all.
local function Clear()
  for i = 1, MAX_POINTS do
    PutOut(i)
    ShowBars(i, nil)
  end
  gems:Hide()
end

--------------------------------------------------------------------------------------------
-- Reading the points
--------------------------------------------------------------------------------------------

--- Combo points can be built: a rogue, or a druid in Cat Form. Only asked when the count is
--- hidden; a readable count is shown whatever your form, as the portrait's ring does.
local function BuildsPoints()
  local _, class = UnitClass("player")
  if class == "ROGUE" then return true end
  return class == "DRUID" and Plain(GetShapeshiftFormID()) == CAT_FORM
end

local function MaxPoints()
  local maxPoints = Plain(UnitPowerMax("player", COMBO_POINTS))
  if not maxPoints then return MAX_POINTS end
  return min(maxPoints, MAX_POINTS)
end

--- Your target's nameplate, if it has one addons may use.
local function TargetPlate()
  if not Plain(UnitExists("target")) then return nil end
  return GetNamePlateForUnit("target")
end

local function Update(instant)
  local plate = TargetPlate()
  local points = GetComboPoints("player", "target")
  local hidden = issecretvalue(points)
  local maxPoints = MaxPoints()

  status.plate = plate ~= nil
  status.points = hidden and "hidden" or tostring(points)
  if hidden then status.seenHidden = true else status.seenPlain = true end

  local show
  if hidden then
    local attackable = UnitCanAttack("player", "target")
    show = BuildsPoints() and (issecretvalue(attackable) or attackable == true)
  else
    show = (points or 0) > 0
  end
  show = show and plate ~= nil and maxPoints > 0
  status.shown = show

  if not gems then
    if not show then return end -- nothing made until there's something to show
    CreateGems()
  end
  -- The gems follow the target's plate even while hidden, so the first point on a new
  -- target lights with its animation.
  if plate ~= currentPlate then
    if currentPlate then Detach() end
    if plate then Attach(plate) end
  end
  if not show then
    Clear()
    return
  end

  -- As wide as your maximum, so the row stays centred.
  gems:SetWidth(maxPoints * POINT_SIZE + (maxPoints - 1) * SPACING)
  for i = 1, MAX_POINTS do
    if hidden then
      PutOut(i)
      ShowBars(i, i <= maxPoints and points or nil)
    else
      ShowBars(i, nil)
      if i <= points then
        local point = gems.points[i]
        point:Show()
        SetLit(point, true, instant)
      else
        PutOut(i)
      end
    end
  end
  gems:Show()
end

-- An error must not stop later updates; /comboplate shows the last one.
local function SafeUpdate(instant)
  local ok, err = pcall(Update, instant)
  if not ok then status.lastError = err end
end

--------------------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------------------

local handlers = {}

handlers.PLAYER_ENTERING_WORLD = function() SafeUpdate(true) end
-- Changing target shows the new target's points at once, as the portrait's ring does.
handlers.PLAYER_TARGET_CHANGED = function() SafeUpdate(true) end
handlers.NAME_PLATE_UNIT_ADDED = function() SafeUpdate(true) end
-- Forever's own event: your points moved to a new target, so no power event comes.
handlers.COMBO_TARGET_CHANGED = function() SafeUpdate() end
handlers.UPDATE_SHAPESHIFT_FORM = function() SafeUpdate() end

-- A plate going away may come back for another mob: let go of it first.
function handlers.NAME_PLATE_UNIT_REMOVED(unit)
  if gems and currentPlate and GetNamePlateForUnit(unit) == currentPlate then Detach() end
end

-- Your own power, registered for you alone.
local playerHandlers = {}

function playerHandlers.UNIT_POWER_FREQUENT(_, powerToken)
  local token = Plain(powerToken)
  if token and token ~= "COMBO_POINTS" then return end -- energy ticks and the like
  SafeUpdate()
end

playerHandlers.UNIT_POWER_UPDATE = playerHandlers.UNIT_POWER_FREQUENT
playerHandlers.UNIT_MAXPOWER = playerHandlers.UNIT_POWER_FREQUENT

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
  local handler = handlers[event] or playerHandlers[event]
  handler(...)
end)
for event in pairs(handlers) do
  -- pcall: registering an event this client doesn't have raises an error.
  pcall(events.RegisterEvent, events, event)
end
for event in pairs(playerHandlers) do
  pcall(events.RegisterUnitEvent, events, event, "player")
end

--------------------------------------------------------------------------------------------
-- /comboplate: what it last read
--------------------------------------------------------------------------------------------

SLASH_COMBOPLATE1 = "/comboplate"
SlashCmdList.COMBOPLATE = function()
  SafeUpdate(true)
  local how
  if status.seenHidden and status.seenPlain then
    how = "readable at times, hidden at others"
  elseif status.seenHidden then
    how = "always hidden so far"
  else
    how = "always readable so far"
  end
  Print(("Combo points on your target: %s (%s since login)."):format(status.points, how))
  if status.seenHidden then
    Print("While hidden, gems show without their animation.")
  end
  Print("Your target's nameplate: " .. (status.plate and "found"
    or "none (no target, enemy nameplates off, or a plate addons can't use)") .. ".")
  Print("Gems shown: " .. (status.shown and "yes" or "no") .. ".")
  if status.lastError then Print("Last error: " .. tostring(status.lastError)) end
end
