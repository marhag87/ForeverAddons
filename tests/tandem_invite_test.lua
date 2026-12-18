-- Tandem mock with several clients: each character loads Tandem from its .toc into its own
-- environment; a simulated network carries whispers, and a simulated party system handles
-- invites, accepting and leaving. Checks that invites follow the set being played: two sets
-- online at once where one main is also main of a bigger set holding the other's main, an
-- invite that goes nowhere, a member leaving on purpose (also when her slot reads offline as
-- she goes, or her whispers are lost for a while) and coming back after a relog, a member busy
-- in another group, and an invite from another set's main. Asserts (PASS/FAIL).
--
-- Run: lua-language-server.exe tandem_invite_test.lua ../Tandem
local addonDir = ...

math.randomseed(11)

---------------------------------------------------------------------------------------------
-- Clock and timers

local clock = 0
local timers = {}

local function Schedule(seconds, fn, interval)
  local t = { at = clock + seconds, fn = fn, interval = interval }
  function t.Cancel(self) self.cancelled = true end
  timers[#timers + 1] = t
  return t
end

local function RunTimers()
  while true do
    local best, bestIndex
    for i, t in ipairs(timers) do
      if not t.cancelled and t.at <= clock and (not best or t.at < best.at) then
        best, bestIndex = t, i
      end
    end
    if not best then
      break
    end
    if best.interval then
      best.at = best.at + best.interval
    else
      table.remove(timers, bestIndex)
    end
    best.fn(best)
  end
  for i = #timers, 1, -1 do
    if timers[i].cancelled then table.remove(timers, i) end
  end
end

local function Run(seconds)
  local stop = clock + seconds
  while clock < stop do
    clock = clock + 0.05
    RunTimers()
  end
end

local C_Timer = {
  After = function(seconds, fn) Schedule(seconds, fn) end,
  NewTimer = function(seconds, fn) return Schedule(seconds, fn) end,
  NewTicker = function(seconds, fn) return Schedule(seconds, fn, seconds) end,
}

local function Latency()
  return 0.05 + math.random() * 0.3
end

---------------------------------------------------------------------------------------------
-- The world: characters, whispers, groups

local clients = {} -- norm -> client
-- bounce = { from, to } (norms): the next whisper between them comes back as offline
local world = { loseInvites = 0 }

local function Norm(name)
  return name:lower()
end

local UnitToNameOf -- client, unit -> name, defined with the game API below

local function Fire(client, event, ...)
  if not client.online then return end
  for _, f in ipairs(client.frames) do
    if f.events[event] and f.scripts.OnEvent then
      f.scripts.OnEvent(f, event, ...)
    end
  end
end

local function RosterChanged(names)
  for _, name in ipairs(names) do
    local c = clients[Norm(name)]
    Schedule(0.05, function() Fire(c, "GROUP_ROSTER_UPDATE") end)
  end
end

function world.Send(from, prefix, text, channel, target)
  if channel ~= "WHISPER" then return 0 end
  local to = clients[Norm(target)]
  if not to or not to.online then return 12 end -- TargetOffline
  local b = world.bounce
  if b and b.from == Norm(from.name) and b.to == Norm(target) then
    world.bounce = nil
    return 12
  end
  Schedule(Latency(), function()
    Fire(to, "CHAT_MSG_ADDON", prefix, text, "WHISPER", from.name)
  end)
  return 0
end

function world.Invite(from, targetName)
  local to = clients[Norm(targetName)]
  local g = from.group
  if not to or not to.online or to.group or to.invite then return end
  if g and (g.leader ~= from.name or #g.members >= 5) then return end
  if world.loseInvites > 0 then
    world.loseInvites = world.loseInvites - 1
    return
  end
  to.invite = from.name
  Schedule(Latency(), function()
    if to.invite == from.name then Fire(to, "PARTY_INVITE_REQUEST", from.name) end
  end)
  Schedule(60, function()
    if to.invite == from.name then to.invite = nil end
  end)
end

function world.Accept(client)
  local fromName = client.invite
  client.invite = nil
  local from = fromName and clients[Norm(fromName)]
  if not from or not from.online or client.group then return end
  local g = from.group
  if g then
    if g.leader ~= from.name or #g.members >= 5 then return end -- the invite is no longer good
  else
    g = { leader = from.name, members = { from.name } }
    from.group = g
  end
  g.members[#g.members + 1] = client.name
  client.group = g
  RosterChanged(g.members)
end

function world.Group(names)
  local g = { leader = names[1], members = {} }
  for _, name in ipairs(names) do
    g.members[#g.members + 1] = name
    clients[Norm(name)].group = g
  end
end

function world.Leave(name)
  local client = clients[Norm(name)]
  local g = client.group
  if not g then return end
  -- The slot the leaver empties reads as offline to the others for a moment, while its name
  -- still reads: a guess at what the game does, and enough to cause the bug 1.2.1 fixes.
  for _, member in ipairs(g.members) do
    local other = clients[Norm(member)]
    if member ~= name then
      for i = 1, 4 do
        if other.env and other.env.UnitName("party" .. i) and UnitToNameOf(other, "party" .. i) == name then
          Fire(other, "UNIT_CONNECTION", "party" .. i, false)
        end
      end
    end
  end
  local affected = { name }
  for i, member in ipairs(g.members) do
    if member == name then table.remove(g.members, i) break end
  end
  client.group = nil
  if #g.members <= 1 then
    for _, member in ipairs(g.members) do
      clients[Norm(member)].group = nil
      affected[#affected + 1] = member
    end
  else
    if g.leader == name then g.leader = g.members[1] end
    for _, member in ipairs(g.members) do affected[#affected + 1] = member end
  end
  RosterChanged(affected)
end

---------------------------------------------------------------------------------------------
-- A client's game API

local M -- a value that can be called or indexed without end
M = setmetatable({}, { __index = function() return M end, __call = function() return nil end })

local NIL = { Upkeep = true, LFGInvitePopup = true }

local function NewFrame(client)
  local f = { events = {}, scripts = {} }
  function f.RegisterEvent(self, event) self.events[event] = true end
  function f.RegisterUnitEvent(self, event) self.events[event] = true end
  function f.UnregisterEvent(self, event) self.events[event] = nil end
  function f.SetScript(self, script, fn) self.scripts[script] = fn end
  setmetatable(f, { __index = function() return function() end end })
  client.frames[#client.frames + 1] = f
  return f
end

local function UnitToName(client, unit)
  if unit == "player" then return client.name end
  local i = unit and tonumber(unit:match("^party(%d)$"))
  local g = client.group
  if not (i and g) then return nil end
  local n = 0
  for _, member in ipairs(g.members) do
    if member ~= client.name then
      n = n + 1
      if n == i then return member end
    end
  end
end

UnitToNameOf = UnitToName

local function NewEnv(client)
  local env = {
    GetTime = function() return clock end,
    C_Timer = C_Timer,
    print = function(...)
      local parts = {}
      for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
      client.printed[#client.printed + 1] = table.concat(parts, " ")
    end,
    CreateFrame = function() return NewFrame(client) end,
    SlashCmdList = {},
    Enum = {
      SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3, ChannelThrottle = 8,
        AddOnMessageLockdown = 11, TargetOffline = 12 },
      LootMethod = { Freeforall = 0, Group = 3 },
    },
    C_ChatInfo = {
      RegisterAddonMessagePrefix = function() end,
      SendAddonMessage = function(prefix, text, channel, target)
        return world.Send(client, prefix, text, channel, target)
      end,
    },
    C_PartyInfo = {
      InviteUnit = function(name) world.Invite(client, name) end,
      GetLootMethod = function() return client.group and client.group.loot or 3 end,
      SetLootMethod = function(method) if client.group then client.group.loot = method end end,
    },
    AcceptGroup = function() world.Accept(client) end,
    StaticPopup_Hide = function() end,
    IsInGroup = function() return client.group ~= nil end,
    IsInRaid = function() return false end,
    GetNumSubgroupMembers = function() return client.group and #client.group.members - 1 or 0 end,
    GetNumGroupMembers = function() return client.group and #client.group.members or 0 end,
    UnitName = function(unit)
      local name = UnitToName(client, unit)
      if not name then return nil end
      return name:match("^(%S+) (%S+)$")
    end,
    UnitIsUnit = function(a, b)
      local na, nb = UnitToName(client, a), UnitToName(client, b)
      return na ~= nil and na == nb
    end,
    UnitIsGroupLeader = function(unit)
      return client.group ~= nil and client.group.leader == UnitToName(client, unit)
    end,
    UnitIsGroupAssistant = function() return false end,
    UnitIsConnected = function(unit)
      local name = UnitToName(client, unit)
      return name ~= nil and clients[Norm(name)].online
    end,
    UnitClass = function() return nil end,
    InCombatLockdown = function() return false end,
    GetCVar = function(name) return client.cvars[name] or "1" end,
    SetCVar = function(name, value) client.cvars[name] = tostring(value) end,
    TandemDB = client.db,
    TandemCharDB = client.chardb,
  }
  env._G = env
  return setmetatable(env, { __index = function(_, k)
    if NIL[k] then return nil end
    local v = _G[k]
    if v ~= nil then return v end
    return M
  end })
end

local function LoadTandem(client)
  client.frames, client.printed = {}, {}
  local env = NewEnv(client)
  local ns = {}
  for line in io.lines(addonDir .. "/Tandem.toc") do
    local file = line:match("^([%w_]+%.lua)%s*$")
    if file then
      local chunk = assert(loadfile(addonDir .. "/" .. file, "t", env))
      chunk("Tandem", ns)
    end
  end
  client.env = env
end

-- Saved sets: each client gets its own copy, as every account keeps its own.
local SETS = {}

local function DefineSet(id, main, names)
  SETS[id] = { main = main, names = names }
end

local function AddClient(name, setIds)
  local db = { sets = {}, debug = false }
  for _, id in ipairs(setIds) do
    local def = SETS[id]
    local members = {}
    for _, member in ipairs(def.names) do members[Norm(member)] = member end
    db.sets[id] = { main = def.main, members = members, rev = 1 }
  end
  local client = { name = name, db = db, chardb = {}, cvars = {}, frames = {}, printed = {}, online = false }
  clients[Norm(name)] = client
  return client
end

local function Login(name)
  local client = clients[Norm(name)]
  client.online = true
  LoadTandem(client)
  Fire(client, "PLAYER_LOGIN")
  Fire(client, "PLAYER_ENTERING_WORLD", true, false)
end

local function Slash(name, msg)
  clients[Norm(name)].env.SlashCmdList.TANDEM(msg)
end

---------------------------------------------------------------------------------------------
-- Checks

local failures = 0

local function Check(name, ok, detail)
  if ok then
    print("PASS " .. name)
  else
    failures = failures + 1
    print("FAIL " .. name .. (detail and (": " .. detail) or ""))
  end
end

local function GroupOf(name)
  local g = clients[Norm(name)].group
  if not g then return "no group" end
  local members = {}
  for _, member in ipairs(g.members) do members[#members + 1] = member end
  table.sort(members)
  return "led by " .. g.leader .. ": " .. table.concat(members, ", ")
end

local function SameGroup(names, leader)
  local g = clients[Norm(names[1])].group
  if not g or g.leader ~= leader or #g.members ~= #names then return false end
  for _, name in ipairs(names) do
    if clients[Norm(name)].group ~= g then return false end
  end
  return true
end

---------------------------------------------------------------------------------------------
-- Sets, made up names. A big set and a pair share their main, and the big set holds the
-- trio's main: the same overlap as playing a trio next to a pair whose main also leads a
-- five-character set.

DefineSet("bigset01", "Ben Big", { "Ben Big", "Ada Two", "Ada Three", "Ada Four", "Ada Five" })
DefineSet("trioset1", "Ada Four", { "Ada Four", "Cy Three", "Cy Four" })
DefineSet("pairset1", "Ben Big", { "Ben Big", "Dee Bank" })

AddClient("Ben Big", { "bigset01", "pairset1" })
AddClient("Ada Two", { "bigset01" })
AddClient("Ada Three", { "bigset01" })
AddClient("Ada Four", { "bigset01", "trioset1" })
AddClient("Ada Five", { "bigset01" })
AddClient("Cy Three", { "trioset1" })
AddClient("Cy Four", { "trioset1" })
AddClient("Dee Bank", { "pairset1" })
AddClient("Eve Stranger", {}) -- someone else's character
clients[Norm("Eve Stranger")].online = true

-- 1. The pair's main logs in first, alone; then the trio, its main a little ahead of the
-- others (so the pair's main hears from her before she hears from them); then the pair's
-- second. Before 1.2.0 the pair's main invited the trio's main here, as a member of the big
-- set, and the trio was left without a leader who could invite.
Login("Ben Big")
Run(3)
Login("Ada Four")
Run(2)
Login("Cy Three")
Run(0.3)
Login("Cy Four")
Run(1)
Login("Dee Bank")
Run(60)
Check("the trio groups under its main", SameGroup({ "Ada Four", "Cy Three", "Cy Four" }, "Ada Four"),
  GroupOf("Ada Four") .. "; " .. GroupOf("Cy Three"))
Check("the pair groups under its main, without the trio's main",
  SameGroup({ "Ben Big", "Dee Bank" }, "Ben Big"), GroupOf("Ben Big"))
local followerMuted = clients[Norm("Cy Three")].cvars.Sound_EnableAllSound == "0"
  and clients[Norm("Ada Four")].cvars.Sound_EnableAllSound ~= "0"
Check("the trio's follower is muted, its main isn't", followerMuted)

-- 5. While the trio is played, an invite from the pair's main (main of the big set too) to
-- the trio's main is left for the player, not accepted.
world.Leave("Ada Four")
Run(5)
Check("the trio's main is out of its group for this part", clients[Norm("Ada Four")].group == nil,
  GroupOf("Ada Four"))
clients[Norm("Ben Big")].env.C_PartyInfo.InviteUnit("Ada Four")
Run(5)
Check("an invite from another set's main isn't accepted while a set is played",
  clients[Norm("Ada Four")].group == nil and clients[Norm("Ada Four")].invite == "Ben Big", GroupOf("Ada Four"))
-- Ada Four left her own group on purpose, so it isn't rebuilt around her.
Run(60)
Check("a main who left her group isn't put back", clients[Norm("Ada Four")].group == nil, GroupOf("Ada Four"))

-- Everyone out for the next part.
for _, c in pairs(clients) do
  if c.online and c.name ~= "Eve Stranger" then
    Fire(c, "PLAYER_LOGOUT")
    c.online = false
  end
  c.group, c.invite = nil, nil
end
timers = {}
Run(1)

-- 2. The big set, all five at once; the first invite is lost on the way.
world.loseInvites = 1
for _, name in ipairs({ "Ben Big", "Ada Two", "Ada Three", "Ada Four", "Ada Five" }) do
  Login(name)
  Run(0.2)
end
Run(60)
Check("an invite that went nowhere is sent again: all five in one group",
  SameGroup({ "Ben Big", "Ada Two", "Ada Three", "Ada Four", "Ada Five" }, "Ben Big"), GroupOf("Ben Big"))

-- 3. A member who leaves on purpose isn't pulled back, though her slot read as offline for a
-- moment as she left (world.Leave).
world.Leave("Ada Five")
Run(120)
Check("a member who left isn't invited again", clients[Norm("Ada Five")].group == nil, GroupOf("Ada Five"))

-- A whisper from the main to her comes back as offline, so the main drops her, until her
-- next keepalive brings her back: still not pulled back in.
world.bounce = { from = Norm("Ben Big"), to = Norm("Ada Five") }
Run(300)
Check("the main did lose her for a while", world.bounce == nil)
Check("nor after the main lost and found her again", clients[Norm("Ada Five")].group == nil, GroupOf("Ada Five"))

-- /tandem invite still brings them back on request.
Slash("Ben Big", "invite")
Run(5)
Check("/tandem invite brings them back", SameGroup({ "Ben Big", "Ada Two", "Ada Three", "Ada Four", "Ada Five" }, "Ben Big"),
  GroupOf("Ben Big"))

-- She leaves again, logs out and back in: the main invites her as at any login.
world.Leave("Ada Five")
Run(5)
Fire(clients[Norm("Ada Five")], "PLAYER_LOGOUT")
clients[Norm("Ada Five")].online = false
Run(30)
Login("Ada Five")
Run(30)
Check("after she logs in again, she's invited", SameGroup({ "Ben Big", "Ada Two", "Ada Three", "Ada Four", "Ada Five" }, "Ben Big"),
  GroupOf("Ben Big"))

for _, c in pairs(clients) do
  if c.online and c.name ~= "Eve Stranger" then
    Fire(c, "PLAYER_LOGOUT")
    c.online = false
  end
  c.group, c.invite = nil, nil
end
timers = {}
Run(1)

-- 4. A trio member still in a group with someone else at login is left alone, and invited
-- once they leave it.
world.Group({ "Eve Stranger", "Cy Three" })
for _, name in ipairs({ "Ada Four", "Cy Three", "Cy Four" }) do
  Login(name)
  Run(0.2)
end
Run(30)
Check("a member in someone else's group isn't pulled out", clients[Norm("Cy Three")].group.leader == "Eve Stranger",
  GroupOf("Cy Three"))
Check("the rest of the trio groups meanwhile", SameGroup({ "Ada Four", "Cy Four" }, "Ada Four"), GroupOf("Ada Four"))
world.Leave("Cy Three")
Run(30)
Check("once that member leaves the other group, they're invited",
  SameGroup({ "Ada Four", "Cy Three", "Cy Four" }, "Ada Four"), GroupOf("Ada Four") .. "; " .. GroupOf("Cy Three"))

print(failures == 0 and "ok" or (failures .. " failed"))
