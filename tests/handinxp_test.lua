-- HandInXP mock: finished quests in a made-up log, in the zone and elsewhere, drawn on both of
-- Blizzard's experience bars. Asserts (PASS/FAIL).
local path = ...
local failed = false
local function Check(name, ok, got)
  if not ok then failed = true end
  print((ok and "PASS " or "FAIL ") .. name .. ((not ok and got ~= nil) and (": " .. tostring(got)) or ""))
end

local timers, printed, asked = {}, {}, {}
local xp, max, rest, money, map = 200, 1000, nil, 0, 10 -- rest: rested experience left
local handler
-- Zones 10 and 20 on continent 1; 11 is a cave in 10, 30 a dungeon right under the continent.
local maps = {
  [1] = { mapID = 1, mapType = 2, parentMapID = 0, name = "Continent" },
  [10] = { mapID = 10, mapType = 3, parentMapID = 1, name = "Green Vale" },
  [20] = { mapID = 20, mapType = 3, parentMapID = 1, name = "Grey Hills" },
  [11] = { mapID = 11, mapType = 5, parentMapID = 10, name = "A Cave" },
  [30] = { mapID = 30, mapType = 4, parentMapID = 1, name = "A Dungeon" },
}
-- place: where the quest's icon is on a zone's map; ends: GetQuestUiMapID's answer.
local log, pois = {}, {}
local noData = {}

local function Texture()
  local t = { shown = true, points = {} }
  function t:SetAtlas(a) self.atlas = a end
  function t:SetDesaturated(d) self.grey = d end
  function t:Hide() self.shown = false end
  function t:Show() self.shown = true end
  function t:ClearAllPoints() self.points = {} end
  function t:SetPoint(p, _, _, x) self.points[p] = x end
  function t:SetWidth(w) self.width = w end
  function t:SetTexCoord(l, r) self.left, self.right = l, r end
  function t:SetVertexColor(r, g, b) self.color = ("%.2f %.2f %.2f"):format(r, g, b) end
  return t
end
local function Container()
  local status = { textures = {}, GetWidth = function() return 500 end }
  function status:CreateTexture(_, layer, _, sub)
    local t = Texture()
    t.layer = layer .. sub
    self.textures[#self.textures + 1] = t
    return t
  end
  return { bars = { [1] = {}, [4] = { StatusBar = status } } }
end
local containers = { Container(), Container() }

local function Find(id)
  for _, q in ipairs(log) do if q.questID == id then return q end end
end

local env = {
  math = math, ipairs = ipairs, pairs = pairs, tostring = tostring,
  print = function(s) printed[#printed + 1] = s end,
  Enum = { UIMapType = { Continent = 2, Zone = 3, Dungeon = 4, Micro = 5 } },
  C_Map = { GetBestMapForUnit = function() return map end, GetMapInfo = function(id) return maps[id] end },
  C_QuestLog = {
    GetNumQuestLogEntries = function() return #log, 99 end,
    GetInfo = function(i) return log[i] end,
    IsComplete = function(id) return Find(id).complete == true end,
    ReadyForTurnIn = function(id) return Find(id).ready end,
    IsFailed = function(id) return Find(id).failed == true end,
    GetRequiredMoney = function(id) return Find(id).cost or 0 end,
    GetQuestsOnMap = function(id) return pois[id] end,
    RequestLoadQuestByID = function(id) asked[#asked + 1] = id end,
  },
  GetNumQuestLeaderBoards = function(i) return log[i].objectives or 1 end,
  GetQuestLogRewardXP = function(id) return noData[id] and 0 or Find(id).xp, 0 end,
  HaveQuestRewardData = function(id) return not noData[id] end,
  GetQuestUiMapID = function(id, ignoreWaypoints)
    local q = Find(id)
    return not ignoreWaypoints and q.waypoint or q.ends or 0
  end,
  GetMoney = function() return money end,
  UnitXP = function() return xp end, UnitXPMax = function() return max end,
  GetXPExhaustion = function() return rest end, unpack = table.unpack,
  BreakUpLargeNumbers = tostring,
  StatusTrackingBarManager = { barContainers = containers },
  StatusTrackingBarInfo = { BarsEnum = { Experience = 4 } },
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end },
  CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function(_, _, fn) handler = fn end }
  end,
  SlashCmdList = {},
}
assert(loadfile(path, "t", env))()

local function Fire(event)
  handler(nil, event)
  local due = timers
  timers = {}
  for _, fn in ipairs(due) do fn() end
end
local zone, other, zoneRested, otherRested
local function Update(event)
  Fire(event or "QUEST_LOG_UPDATE")
  local t = containers[1].bars[4].StatusBar.textures
  zoneRested, zone, otherRested, other = t[1], t[2], t[3], t[4]
end
local function Span(t)
  return t.shown and ("%.0f-%.0f"):format(t.points.TOPLEFT, t.points.TOPLEFT + t.width) or "hidden"
end

Update("PLAYER_ENTERING_WORLD")
Check("nothing finished: nothing shown", Span(zone) == "hidden" and Span(other) == "hidden")

log = {
  { questID = 0, title = "Green Vale", isHeader = true },
  { questID = 1, title = "Here", xp = 100, complete = true },
  { questID = 2, title = "Here, by its map only", xp = 50, complete = true, ends = 10 },
  { questID = 3, title = "Elsewhere", xp = 200, complete = true, ends = 20, waypoint = 10 },
  { questID = 4, title = "Not finished", xp = 400 },
  { questID = 5, title = "Failed", xp = 400, complete = true, failed = true },
  { questID = 6, title = "Hidden", xp = 400, complete = true, isHidden = true },
}
pois = { [10] = { { questID = 1 }, { questID = 4 } }, [20] = { { questID = 3 } } }
-- 1000 experience over 500 pixels: 200 you have, 150 here, 200 elsewhere.
Update()
Check("the zone's follow what you have", Span(zone) == "100-175", Span(zone))
Check("the rest follow those", Span(other) == "175-275", Span(other))
Check("cut from the fill at its place", zone.left == 0.2 and zone.right == 0.35, zone.left)
Check("under the bar's own fill", zone.layer == "BACKGROUND2", zone.layer)
Check("drawn grey, to be coloured", zone.grey and zone.atlas ~= nil)
local second = containers[2].bars[4].StatusBar.textures
Check("on Blizzard's other bar too", Span(second[2]) == "100-175" and Span(second[4]) == "175-275")

local colors, seen = { zone, other, zoneRested, otherRested }, {}
for _, t in ipairs(colors) do
  Check("four colours", t.color and not seen[t.color], t.color)
  seen[t.color] = true
end
local function Spans() return ("%s %s %s %s"):format(Span(zoneRested), Span(zone), Span(otherRested), Span(other)) end
Check("not rested: none in the rested colours", Spans() == "hidden 100-175 hidden 175-275", Spans())
rest = 1000
Update("UPDATE_EXHAUSTION")
Check("rested past them all: all in the rested colours", Spans() == "100-175 hidden 175-275 hidden", Spans())
rest = 50
Update("UPDATE_EXHAUSTION")
Check("rested ends in the zone's", Spans() == "100-125 125-175 hidden 175-275", Spans())
rest = 250
Update("UPDATE_EXHAUSTION")
Check("rested ends in the others", Spans() == "100-175 hidden 175-225 225-275", Spans())
rest = 150
Update("UPDATE_EXHAUSTION")
Check("rested ends between them", Spans() == "100-175 hidden hidden 175-275", Spans())
rest = nil

map = 20
Update("ZONE_CHANGED_NEW_AREA")
Check("another zone: its own", Span(zone) == "100-200" and Span(other) == "200-275", Span(zone))
map = 11
Update("ZONE_CHANGED_INDOORS")
Check("a cave counts as its zone", Span(zone) == "100-175", Span(zone))
map = 30
Update()
Check("a dungeon: all elsewhere", Span(zone) == "hidden" and Span(other) == "100-275", Span(other))
env.SlashCmdList.HANDINXP()
Check("a dungeon isn't its continent", printed[1]:find("in A Dungeon", 1, true), printed[1])
map = nil
Update()
Check("no map: all elsewhere", Span(zone) == "hidden" and Span(other) == "100-275", Span(other))
map = 10

xp = 800
Update("PLAYER_XP_UPDATE")
Check("more than the level needs: to the end", Span(zone) == "400-475" and Span(other) == "475-500", Span(other))
xp = 900
Update("PLAYER_XP_UPDATE")
Check("the zone's alone reach the end", Span(zone) == "450-500" and Span(other) == "hidden", Span(zone))
xp = 200

-- Only someone to talk to: finished, unless it costs more than you have or it's under way.
log = { { questID = 7, title = "Letter", xp = 100, objectives = 0, cost = 50, ends = 10 } }
Update()
Check("can't pay: not finished", Span(zone) == "hidden", Span(zone))
money = 50
Update()
Check("nothing left to do but talk", Span(zone) == "100-150", Span(zone))
log[1].startEvent = true
Update()
Check("an event to see through first", Span(zone) == "hidden", Span(zone))
log = { { questID = 8, title = "Ready", xp = 100, ready = true, ends = 10 } }
Update()
Check("ready to hand in counts", Span(zone) == "100-150", Span(zone))

-- Rewards the game hasn't loaded yet.
noData[8] = true
Update()
Update()
Check("asked for once", #asked == 1 and asked[1] == 8, #asked)
noData[8] = nil
Update("QUEST_DATA_LOAD_RESULT")
Check("shown when they come", Span(zone) == "100-150", Span(zone))

-- Bursts of events make one update.
handler(nil, "QUEST_LOG_UPDATE")
handler(nil, "QUEST_LOG_UPDATE")
Check("one update for a burst", #timers == 1, #timers)
timers[1]()

log[2] = { questID = 9, title = "Far", xp = 50, complete = true, ends = 20 }
printed = {}
env.SlashCmdList.HANDINXP()
local text = table.concat(printed, "\n")
Check("the command tells how much", text:find("100 (10.0%) in Green Vale, 150 (15.0%) in all", 1, true), text)
Check("and where", text:find("Ready: 100, here", 1, true) and text:find("Far: 50, Grey Hills", 1, true), text)
print(failed and "FAILED" or "ok")
