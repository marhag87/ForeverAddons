-- Mock test for RideBell: a stand-in for the parts of Wuber it uses. Asserts (PASS/FAIL).
-- Run: lua-language-server.exe ridebell_test.lua ../RideBell/RideBell.lua
local file = ...
local clock = 1000
local sent, offline = {}, false
local listeners = {}
local failed = false

local function Check(label, cond, detail)
  if not cond then failed = true end
  print((cond and "PASS " or "FAIL ") .. label .. (cond and "" or (detail and (": " .. tostring(detail)) or "")))
end

function GetTime() return clock end

Wuber = {
  Listen = function(name, fn) listeners[name] = fn end,
  Clean = function(text, max) return (text:gsub("[~|]", "")):sub(1, max) end,
  Full = function(name) return name end,
  Me = function() return "Driver One" end,
  Drive = {
    customers = {},
    Ring = function(text)
      if offline then return false end
      sent[#sent + 1] = text
      return true
    end,
    Classify = function(msg)
      if type(msg) ~= "string" then return "other" end
      if msg:find("cancel") then return "cancel" elseif msg:find("much") then return "price" end
      return msg:find("summon") and "request" or "other"
    end,
  },
}
local DR = Wuber.Drive
local count, banner, onLogin = 3, nil, nil -- three alerts left from an earlier session
DR.BellAlert = function(text) count, banner = count + 1, text return true end
DR.BellClear = function() count = 0 end
DR.BellDismiss = function() banner = nil end
Wuber.OnLogin = function(fn) onLogin = fn end
assert(loadfile(file))("RideBell", {})

local function Rider(name, source, state, msg)
  local c = { key = name:lower(), name = name, source = source, state = state, msg = msg }
  DR.customers[c.key] = c
  listeners.DRIVE()
  return c
end
local function Take()
  local list = sent
  sent = {}
  return list
end

-- Everything Wuber itself rings for is stopped; its test still goes out.
Check("payments don't ring", DR.Ring("Driver One: Rider Two paid 1g") == false and #sent == 0)
Check("a blocked action doesn't ring", DR.Ring("Driver One: the game blocked x - see chat", true) == false and #sent == 0)
Check("the test does", DR.Ring("Test from Driver One - the alert works", true) and #Take() == 1)

-- Requests, one alert each.
local c = Rider("Rider Two", "public", "lead", "LF summon ~to the~ Swamp")
local got = Take()
Check("a request in public chat rings, with what they said", #got == 1
  and got[1] == "Driver One: summon request from Rider Two: LF summon to the Swamp", got[1])
for _, state in ipairs({ "queued", "invited", "joined", "summoning", "waiting", "arrived", "paid" }) do
  c.state = state
  if state == "queued" then listeners.DRIVE_REQUEST(c) end
  listeners.DRIVE()
end
got = Take()
Check("the rest of that ride only takes the banner away", #got == 1 and got[1]:find("^Invited %- ") ~= nil, #got)
local wuber = { key = "rider three", name = "Rider Three", source = "wuber", state = "queued" }
DR.customers[wuber.key] = wuber
listeners.DRIVE_REQUEST(wuber)
listeners.DRIVE()
got = Take()
Check("a Wuber request rings once", #got == 1 and got[1] == "Driver One: summon request from Rider Three", got[1])
Rider("Rider Four", "whisper", "lead", "how much?")
Check("a whisper asking the price rings", #Take() == 1)

-- Not requests.
local chat = Rider("Rider Five", "whisper", "lead", "nice hat")
Check("a whisper about something else doesn't", #Take() == 0)
chat.msg = "summon pls"
listeners.DRIVE()
Check("until they ask", #Take() == 1)
Rider("Rider Six", "group", "joined")
Rider("Rider Seven", "manual", "queued")
Rider("Rider Eight", "relay", "queued")
Check("riders added by hand, in the group or passed on don't", #Take() == 0)

-- Asking again.
DR.customers[c.key] = nil
clock = clock + 60
Rider("Rider Two", "public", "lead", "LF summon")
Check("the same player a minute later is quiet", #Take() == 0)
DR.customers[c.key] = nil
clock = clock + 120
c = Rider("Rider Two", "public", "lead", "LF summon")
Check("later it's a new request", #Take() == 1)
c.state = "done"
listeners.DRIVE()
Take()
clock = clock + 300
c.state = "queued"
listeners.DRIVE_REQUEST(c)
Check("so is one after a finished ride", #Take() == 1)

-- Inviting them takes the banner away on the other account.
c = Rider("Rider Ten", "public", "lead", "LF summon")
local alert = Take()[1]
c.source, c.state = "manual", "queued"
listeners.DRIVE()
Check("nothing is sent before the invite", #Take() == 0)
c.state = "invited"
listeners.DRIVE()
listeners.DRIVE()
got = Take()
Check("inviting them is told once", #got == 1 and got[1] == "Invited - Driver One: summon request from Rider Ten", got[1])
DR.BellAlert(alert)
Check("(the banner is up)", banner == alert and banner ~= nil)
Check("the banner goes", DR.BellAlert(got[1]) == false and banner == nil)
DR.BellAlert("Driver One: summon request from Rider Tenfold")
DR.BellAlert(got[1])
Check("not a later one, even with a name that starts the same", banner == "Driver One: summon request from Rider Tenfold")
banner = nil

local early = Rider("Rider Eleven", "whisper", "queued", "summon pls")
Rider("Rider Twelve", "wuber", "queued")
Take()
early.state = "invited"
listeners.DRIVE()
Check("inviting someone whose banner was replaced sends nothing", #Take() == 0)
local late = DR.customers["rider twelve"]
clock = clock + 90
late.state = "invited"
listeners.DRIVE()
Check("nor does an invite after the banner's minute", #Take() == 0)

local auto = Rider("Rider Thirteen", "wuber", "queued")
Take()
auto.state, auto.autoInvited = "invited", true
listeners.DRIVE()
auto.state = "joined"
listeners.DRIVE()
Check("Wuber's own invite leaves the banner up", #Take() == 0)
auto.state = "summoning"
listeners.DRIVE()
Check("until you summon them", #Take() == 1)

-- The alert character is offline for a moment.
offline = true
Rider("Rider Nine", "wuber", "queued")
offline = false
listeners.DRIVE()
Check("a request that couldn't be sent rings later", #Take() == 1)
offline = true
c = Rider("Rider Fourteen", "wuber", "queued")
offline = false
c.state = "invited"
listeners.DRIVE()
Check("but not once you've invited them", #Take() == 0)

-- The alert character's side.
onLogin()
Check("a count left from before is cleared at login", count == 0, count)
Check("an alert shows its banner", DR.BellAlert("Driver One: summon request from Rider Two") == true
  and banner == "Driver One: summon request from Rider Two")
Check("and no count", count == 0, count)

-- A Wuber without what we use is left alone.
local own = function() return true end
Wuber = { Drive = { Ring = own } }
assert(loadfile(file))("RideBell", {})
Check("a changed Wuber keeps its own alerts", Wuber.Drive.Ring == own)

print(failed and "FAILED" or "ok")
