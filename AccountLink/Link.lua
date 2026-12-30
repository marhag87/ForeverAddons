-- Link.lua
-- Pairing, sessions, and keeping other addons' data about your characters in step between your
-- accounts.
--
-- Two accounts pair once: a popup on the other client confirms, and both keep a shared secret.
-- While both are online, grouped or not, they prove the secret to each other and hold a session.
-- They find each other by whisper: each account knows the names of the others' characters and
-- pings them at login. A ping to the group covers characters the others haven't heard of. Every
-- two accounts that share data pair with each other (five accounts: ten pairs); /alink pair with
-- no name asks everyone in the party not paired yet.
--
-- Addons register datasets: tables keyed by character. This account's characters are its own;
-- the partner's arrive as copies ("mirrors"). At the start of a session each side tells the other,
-- per dataset, which of its characters it holds, with a fingerprint of each. The owner sends full
-- copies where those differ, and after that only small change lists as the addon reports changes.
-- Full copies wait while the sender is in an instance, where the game only lets about one message
-- a second through.
--
-- An account that was offline when a character changed can also get the copy from someone other
-- than its owner: the owner stamps its characters with a version, partners tell each other which
-- versions they hold of other accounts' characters, and whoever is behind asks for the newer copy,
-- unless the owner itself is connected.
--
-- API (global AccountLink):
--   AccountLink.Register(name, spec) once the addon's data is ready. spec:
--     state       a table in the addon's saved variables; AccountLink keeps state.owned
--                 (characters logged in on this account), state.mirrors (copies received,
--                 key -> { partner, rev, v, updated }) and state.stamps (versions of our own
--                 characters, key -> { v, touched }) in it.
--     Store()     returns the table of character key -> data, own characters and copies alike.
--                 Copies are written into it.
--     CurrentKey() returns the logged-in character's key.
--     Valid(data) optional: false drops a received copy.
--     OnMirrored(key) optional: called after a copy arrived or changed (state.mirrors is set).
--     title       optional: what the data is, for the pairing popup and /alink.
--   AccountLink.Changed(name, key)  one of this account's characters changed.
--   AccountLink.Resync(name)        asks the partner for fresh full copies; nil name: every dataset.
--   AccountLink.Pair(name) (nil or "": everyone in the party), AccountLink.Unpair(),
--   AccountLink.PrintStatus(), AccountLink.ToggleDebug().

local _, ns = ...
local Util, Comms = ns.Util, ns.Comms

local Link = {}
ns.Link = Link

AccountLink = {}

local PING_INTERVAL = 60 -- seconds between looking for the other account in our group while not connected
local CALL_INTERVAL = 300 -- seconds between whispering its known characters, after two rounds a minute apart
local MAX_NAMES = 60 -- characters remembered per partner from the lists they send
local INTRO_COOLDOWN = 5 -- seconds before answering another ping from the same name
local FLUSH_DELAY = 1.5 -- seconds to collect changes before sending them
local PAIR_TIMEOUT = 60 -- seconds a pairing request stays open
local CHECK_INTERVAL = 600 -- seconds between fingerprint checks of the copies we hold
local CHECK_TICK = 30 -- seconds between looking whether a check is due and things are quiet
local QUIET_BEFORE_CHECK = 30 -- seconds without traffic before a check, so copies aren't mid-update
local RELAY_WAIT = 10 -- seconds to wait for the owner and for more offers before asking for a copy
local RELAY_RETRY = 300 -- seconds before asking again for a copy that didn't come

local db -- AccountLinkDB
local ready = false
local datasets = {} -- name -> { name, spec }
local order = {} -- dataset names in the order they registered
-- partner account id -> { id, name, norm, started, boot, lastDoc, lastCheck, theirs, manifests, offers,
-- sync } for the session's other character. theirs[dataset] = set of its own keys;
-- manifests[dataset] = its latest manifest, kept for datasets that register here later;
-- offers[dataset] = owner id -> { key -> version }, its copies of other accounts' characters.
-- sync[dataset] is what we know of that partner's copies, { shadows, dirty, asked, recheck },
-- where per character key:
--   shadows: { rev, v, data, pending, sentAt }, what the partner holds of it
--   dirty: true while it has changes not yet sent
--   asked: true once we've asked for a full copy this session
--   recheck: fingerprint of the full copy a check made us send
local peers = {}
local peerIdByNorm = {} -- normalized name -> partner account id, for active sessions
local lastIntro = {} -- normalized name -> time we last introduced ourselves after a ping
local deferred = {} -- partner id -> { dataset -> { key -> rev } }: full copies waiting for us to leave an instance
local fetching = {} -- dataset -> { key -> { v, till } }: copies of a third account's characters we've asked for
local flushTimer, rosterTimer, fetchTimer
local nextCall, calls = 0, 0 -- when to whisper the partners' characters again, and how often we have
local pendingPairs = {} -- normalized name -> { nonce, expires }: our pairing requests waiting for an answer
-- Names this load of the UI in pings and introductions, so a ping that was sent before the
-- partner heard from us can be told apart from one sent after the partner reloaded.
local bootId = Util.RandomString(6)

local function InitDB()
	AccountLinkDB = AccountLinkDB or {}
	db = AccountLinkDB
	db.accountId = db.accountId or Util.RandomString(12)
	db.partners = db.partners or {} -- partner account id -> { secret, characters = { norm -> name }, paired }
	db.own = db.own or {} -- norm -> name: characters logged in on this account
end

-- "First Surname" of the logged-in character, the way other clients see it as a sender.
local function MyName()
	return Util.FullUnitName("player") or UnitName("player")
end

-- Proves knowing the pairing secret without sending it; bound to both names, so it can't be
-- replayed between other characters.
local function Proof(secret, from, to)
	return Util.Hash(secret .. "|" .. Util.Norm(from) .. ">" .. Util.Norm(to) .. "|" .. secret)
end

local function Store(set)
	return set.spec.Store() or {}
end

local function Mirrored(set, key)
	if set.spec.OnMirrored then
		local ok, err = pcall(set.spec.OnMirrored, key)
		if not ok then
			Util.Debug(("%s: OnMirrored failed: %s"):format(set.name, tostring(err)))
		end
	end
end

-- What we know of one partner's copies of a dataset. Every partner has its own: a change has to
-- reach all of them.
local function SyncState(peer, set)
	local state = peer.sync[set.name]
	if not state then
		state = { shadows = {}, dirty = {}, asked = {}, recheck = {} }
		peer.sync[set.name] = state
	end
	return state
end

-- Versions of our own characters. Only the owner hands them out, so of two copies the one with the
-- higher version is newer, whoever holds them. A change makes the next version the moment it's
-- first sent, so partners who get the same data get the same version.
local function Stamp(set, key)
	local stamps = set.spec.state.stamps
	local stamp = stamps[key]
	if not stamp then
		stamp = { touched = true }
		stamps[key] = stamp
	end
	return stamp
end

local function VersionOf(set, key)
	local stamp = Stamp(set, key)
	if stamp.touched then
		stamp.v = math.max((stamp.v or 0) + 1, time())
		stamp.touched = nil
	end
	return stamp.v
end

-- Compares a partner's fingerprint of one of our characters with what we have. Returns whether
-- its copy matches. versions collects the ones that match but carry another version.
local function Matches(set, key, data, held, versions)
	local stamp = Stamp(set, key)
	local heldVersion = held and tonumber(held.v) or 0
	local sameVersion = heldVersion > 0 and heldVersion == stamp.v
	if heldVersion > (stamp.v or 0) then
		-- We lost what we last saved (a crash, say): start above the versions others have seen.
		stamp.v, stamp.touched = heldVersion, true
	end
	if not held or held.h ~= Util.ContentHash(data) then
		if sameVersion then
			stamp.touched = true -- it changed without the addon telling us
		end
		return false
	end
	if sameVersion then
		stamp.touched = nil
	else
		versions[key] = VersionOf(set, key)
	end
	return true
end

local function SendVersions(peer, set, versions)
	if next(versions) then
		Comms.SendDocument(peer.name, { t = "same", ds = set.name, v = versions })
	end
end

local function DeferredFor(partnerId, set)
	deferred[partnerId] = deferred[partnerId] or {}
	deferred[partnerId][set.name] = deferred[partnerId][set.name] or {}
	return deferred[partnerId][set.name]
end

---------------------------------------------------------------------------------------------
-- Sending our characters: full copies and change lists.

local Flush

local function FlushSoon()
	if not flushTimer then
		flushTimer = C_Timer.NewTimer(FLUSH_DELAY, Flush)
	end
end

local function SendSnapshot(peer, set, key, baseRev)
	local data = Store(set)[key]
	if not data then
		return
	end
	local state = SyncState(peer, set)
	local shadow = { rev = baseRev + 1, v = VersionOf(set, key), data = Util.Copy(data), pending = true, sentAt = GetTime() }
	state.shadows[key] = shadow
	state.dirty[key] = nil
	local sent = Comms.SendDocument(peer.name,
		{ t = "snap", ds = set.name, key = key, r = shadow.rev, v = shadow.v, data = data },
		function()
			shadow.pending = nil
			if state.dirty[key] then
				FlushSoon()
			end
		end)
	if not sent then
		state.shadows[key] = nil
	end
end

local function QueueSnapshot(peer, set, key, baseRev)
	if IsInInstance() then
		DeferredFor(peer.id, set)[key] = baseRev
		SyncState(peer, set).shadows[key] = nil
	else
		SendSnapshot(peer, set, key, baseRev)
	end
end

-- Passes our copy of a third account's character on to a partner that asked for it.
local function SendRelay(peer, set, key)
	local data, mirror = Store(set)[key], set.spec.state.mirrors[key]
	if data and mirror and mirror.partner ~= peer.id then
		Util.Debug(("passing on %s %s to %s"):format(set.name, key, peer.name))
		Comms.SendDocument(peer.name, { t = "relay", ds = set.name, key = key, o = mirror.partner, v = mirror.v or 0,
			u = mirror.updated, data = data })
	end
end

local function SendDeferred()
	if IsInInstance() then
		return
	end
	for partnerId, byDataset in pairs(deferred) do
		local peer = peers[partnerId]
		if peer then
			for name, keys in pairs(byDataset) do
				local set = datasets[name]
				if set then
					for key, rev in pairs(keys) do
						if set.spec.state.mirrors[key] then
							SendRelay(peer, set, key)
						else
							SendSnapshot(peer, set, key, rev)
						end
					end
				end
			end
		end
		deferred[partnerId] = {}
	end
end

-- Sends one partner what changed since its copies, for every character an addon reported
-- changes on. One change list per character is in flight at a time; later changes wait and go
-- out together.
local function FlushTo(peer, set)
	local store, mirrors = Store(set), set.spec.state.mirrors
	local state = SyncState(peer, set)
	for key in pairs(state.dirty) do
		local shadow = state.shadows[key]
		local data = store[key]
		if not data or mirrors[key] then
			state.dirty[key] = nil
		elseif shadow and not shadow.pending then
			state.dirty[key] = nil
			local changes = Util.Diff(shadow.data, data)
			if #changes > 0 then
				local base = shadow.rev
				shadow.rev = base + 1
				shadow.v = VersionOf(set, key)
				Util.Apply(shadow.data, Util.Copy(changes)) -- a copy: later changes are applied inside these tables
				shadow.pending = true
				shadow.sentAt = GetTime()
				Comms.SendDocument(peer.name, { t = "delta", ds = set.name, key = key, b = base, r = shadow.rev,
					v = shadow.v, c = changes },
					function()
						shadow.pending = nil
						if state.dirty[key] then
							FlushSoon()
						end
					end)
			else
				local stamp = Stamp(set, key)
				if shadow.v == stamp.v then
					stamp.touched = nil -- nothing changed after all
				end
			end
		end
	end
end

function Flush()
	flushTimer = nil
	for _, name in ipairs(order) do
		for _, peer in pairs(peers) do
			FlushTo(peer, datasets[name])
		end
	end
end

---------------------------------------------------------------------------------------------
-- Sessions.

local function EndSession(partnerId)
	local peer = peers[partnerId]
	if not peer then
		return
	end
	peers[partnerId] = nil
	peerIdByNorm[peer.norm] = nil
	Comms.Forget(peer.name)
	deferred[partnerId] = nil
	Util.Debug("session with " .. peer.name .. " ended")
end

-- A fingerprint of each copy we hold of the partner's characters.
local function HeldFingerprints(peer, set)
	local have = {}
	local store = Store(set)
	for key, mirror in pairs(set.spec.state.mirrors) do
		local data = store[key]
		if mirror.partner == peer.id and data then
			have[key] = { h = Util.ContentHash(data), r = mirror.rev or 0, v = mirror.v }
		end
	end
	return have
end

-- Tells the partner which of its characters we hold (with a fingerprint of each), and which
-- characters are ours. With fresh, claims to hold nothing, so the partner sends full copies of
-- everything.
local function SendManifest(peer, set, fresh)
	local own = {}
	for key in pairs(set.spec.state.owned) do
		own[#own + 1] = key
	end
	Comms.SendDocument(peer.name, { t = "manifest", ds = set.name, have = fresh and {} or HeldFingerprints(peer, set),
		own = own })
end

-- Tells the partner which versions we hold of other accounts' characters, so it can ask for those
-- it's behind on. We offer them even while we're linked with their owner: when the owner has just
-- logged off, we may not have noticed yet.
local function SendOffer(peer, set)
	local by
	local store = Store(set)
	for key, mirror in pairs(set.spec.state.mirrors) do
		local owner = mirror.partner
		if owner and owner ~= peer.id and db.partners[owner] and store[key] then
			by = by or {}
			by[owner] = by[owner] or {}
			by[owner][key] = mirror.v or 0
		end
	end
	if by then
		Comms.SendDocument(peer.name, { t = "offer", ds = set.name, by = by })
	end
end

-- Whether a partner's copy of a third account's character is worth having: only from an account
-- we're paired with too, not while that account is connected (it sends its own), only over an
-- older copy of the same account's, and never over data that isn't a copy.
local function Wants(set, owner, key, version)
	local state = set.spec.state
	if type(key) ~= "string" or type(version) ~= "number" or not db.partners[owner] or peers[owner]
		or state.owned[key] or key == set.spec.CurrentKey() then
		return false
	end
	local mirror = state.mirrors[key]
	if mirror then
		return mirror.partner == owner and version > (mirror.v or 0)
	end
	return Store(set)[key] == nil
end

-- Asks for the copies our partners hold newer versions of, each from one partner with the newest.
local function FetchOffered()
	fetchTimer = nil
	local now = GetTime()
	for _, name in ipairs(order) do
		local set = datasets[name]
		local best = {} -- key -> { v, peer }
		for _, peer in pairs(peers) do
			for owner, keys in pairs(peer.offers[name] or {}) do
				for key, version in pairs(type(keys) == "table" and keys or {}) do
					if Wants(set, owner, key, version) and not (best[key] and best[key].v >= version) then
						best[key] = { v = version, peer = peer }
					end
				end
			end
		end
		fetching[name] = fetching[name] or {}
		local requests = {} -- peer -> keys
		for key, offer in pairs(best) do
			local asked = fetching[name][key]
			if not (asked and asked.v >= offer.v and now < asked.till) then
				fetching[name][key] = { v = offer.v, till = now + RELAY_RETRY }
				requests[offer.peer] = requests[offer.peer] or {}
				table.insert(requests[offer.peer], key)
			end
		end
		for peer, keys in pairs(requests) do
			Comms.SendDocument(peer.name, { t = "fetch", ds = name, keys = keys })
		end
	end
end

local function FetchSoon()
	if fetchTimer then
		fetchTimer:Cancel()
	end
	fetchTimer = C_Timer.NewTimer(RELAY_WAIT, FetchOffered)
end

-- Every so often, while nothing is moving, the fingerprints of our copies go to the partner
-- again; it sends full copies of any that drifted without a change list noticing. Our offers go
-- along, for changes the partner missed before their owner logged off.
local function CheckPeers()
	local now = GetTime()
	for _, peer in pairs(peers) do
		if now - (peer.lastCheck or peer.started) >= CHECK_INTERVAL and now - (peer.lastDoc or 0) >= QUIET_BEFORE_CHECK
			and not Comms.IsBusy(peer.name) then
			peer.lastCheck = now
			Util.Debug("checking copies with " .. peer.name)
			for _, name in ipairs(order) do
				Comms.SendDocument(peer.name, { t = "check", ds = name, have = HeldFingerprints(peer, datasets[name]) })
				SendOffer(peer, datasets[name])
			end
		end
	end
end

-- Our characters' names, so the partner's account can find us on any of them next time.
local function SendNames(peer)
	local names = {}
	for _, name in pairs(db.own) do
		names[#names + 1] = name
	end
	Comms.SendDocument(peer.name, { t = "names", names = names })
end

local function LearnNames(peer, names)
	local characters = db.partners[peer.id].characters
	local count = 0
	for _ in pairs(characters) do
		count = count + 1
	end
	for _, name in ipairs(type(names) == "table" and names or {}) do
		if type(name) == "string" and #name > 0 and #name <= 60 then
			local norm = Util.Norm(name)
			if not characters[norm] and not db.own[norm] and count < MAX_NAMES then
				characters[norm] = name
				count = count + 1
			end
		end
	end
end

local function StartSession(partnerId, name)
	local old = peers[partnerId]
	EndSession(partnerId)
	local peer = { id = partnerId, name = name, norm = Util.Norm(name), started = GetTime(), theirs = {}, manifests = {},
		offers = {}, sync = {} }
	peers[partnerId] = peer
	peerIdByNorm[peer.norm] = partnerId
	deferred[partnerId] = {}
	db.partners[partnerId].characters[peer.norm] = name
	for _, setName in ipairs(order) do
		SendManifest(peer, datasets[setName])
		SendOffer(peer, datasets[setName])
	end
	SendNames(peer)
	if not old or old.norm ~= peer.norm then
		Util.Print("linked with " .. name)
	end
end

local function SendIntro(partnerId, target, wantReply)
	local partner = db.partners[partnerId]
	if not partner then
		return
	end
	Comms.SendControl("WHISPER", target, ("I:%s:%s:%d:%s"):format(db.accountId,
		Proof(partner.secret, MyName(), target), wantReply and 1 or 0, bootId))
end

local function GroupChannel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	elseif IsInGroup() then
		return "PARTY"
	end
end

-- Whispers a ping to every character we know of partners who aren't connected, whichever of them
-- they're on. At login, a minute later, then every five minutes: a partner who comes online
-- pings us, so later rounds only catch what got lost. Those wait while we're in an instance,
-- where the game lets few messages through.
local function CallPartners()
	local now = GetTime()
	if not ready or now < nextCall or (calls > 0 and IsInInstance()) then
		return
	end
	local text = "P:" .. db.accountId .. ":" .. bootId
	local called = false
	for partnerId, partner in pairs(db.partners) do
		if not peers[partnerId] then
			for norm, name in pairs(partner.characters) do
				if not db.own[norm] then
					called = true
					Comms.SendCall(name, text, function()
						return db.partners[partnerId] ~= nil and peers[partnerId] == nil
					end)
				end
			end
		end
	end
	if called then
		calls = calls + 1
		nextCall = now + (calls == 1 and PING_INTERVAL - 5 or CALL_INTERVAL - 5) -- the ticker's beat, not just after it
	end
end

-- Announces this account to the group while some partner isn't connected yet, for characters the
-- partner doesn't know the name of. The ping carries only the account id; the partner answers
-- with a whispered introduction.
local function Ping()
	if not ready then
		return
	end
	local missing = false
	for partnerId in pairs(db.partners) do
		if not peers[partnerId] then
			missing = true
		end
	end
	local channel = GroupChannel()
	if missing and channel then
		Comms.SendControl(channel, nil, "P:" .. db.accountId .. ":" .. bootId)
	end
end

function Link.IsTrusted(sender)
	return peerIdByNorm[Util.Norm(sender)] ~= nil
end

-- False only when the name is in our group and shown as offline.
function Link.IsReachable(target)
	local norm = Util.Norm(target)
	for i = 1, GetNumSubgroupMembers() do
		local unit = "party" .. i
		local name = Util.FullUnitName(unit)
		if name and Util.Norm(name) == norm then
			local connected = UnitIsConnected(unit)
			return Util.IsHidden(connected) or connected
		end
	end
	return true
end

function Link.OnPeerGone(target)
	local norm = Util.Norm(target)
	if pendingPairs[norm] then
		pendingPairs[norm] = nil
		Util.Print(target .. " isn't online, so the pairing request didn't reach them")
	end
	local partnerId = peerIdByNorm[norm]
	if partnerId then
		EndSession(partnerId)
		FetchSoon() -- its characters can come from another partner now
	end
end

---------------------------------------------------------------------------------------------
-- Receiving the partner's characters.

local function Accepts(peer, set, key)
	if type(key) ~= "string" then
		return false
	end
	if key == set.spec.CurrentKey() or set.spec.state.owned[key] then
		Util.Debug(("ignored %s %s from %s: it belongs to this account"):format(set.name, key, peer.name))
		return false
	end
	return true
end

local documents = {}

-- What the partner holds of our characters decides what we send: a full copy where its copy is
-- missing or differs, nothing where it matches.
function documents.manifest(peer, set, doc)
	local state, store = set.spec.state, Store(set)
	local theirs = {}
	for _, key in ipairs(type(doc.own) == "table" and doc.own or {}) do
		if type(key) == "string" then
			theirs[key] = true
			-- They've logged in on it, so it's theirs, even if we hold a copy we took for ours.
			if not state.owned[key] and not state.mirrors[key] and key ~= set.spec.CurrentKey() and store[key] then
				state.mirrors[key] = { partner = peer.id, rev = -1 }
			end
		end
	end
	peer.theirs[set.name] = theirs
	local sync = SyncState(peer, set)
	local have = type(doc.have) == "table" and doc.have or {}
	local versions = {}
	for key, data in pairs(store) do
		if not state.mirrors[key] and not theirs[key] then
			local held = type(have[key]) == "table" and have[key] or nil
			local heldRev = held and tonumber(held.r) or 0
			if Matches(set, key, data, held, versions) then
				sync.shadows[key] = { rev = heldRev, v = VersionOf(set, key), data = Util.Copy(data) }
				if sync.dirty[key] then
					FlushSoon()
				end
			else
				QueueSnapshot(peer, set, key, heldRev)
			end
		end
	end
	SendVersions(peer, set, versions)
end

-- The partner's periodic fingerprints of its copies of our characters. Characters with changes
-- on the way, or sent recently, are left out: their copies may simply not have caught up yet.
function documents.check(peer, set, doc)
	local state, sync = set.spec.state, SyncState(peer, set)
	local have = type(doc.have) == "table" and doc.have or {}
	local now = GetTime()
	local waiting = deferred[peer.id] and deferred[peer.id][set.name] or {}
	local theirs = peer.theirs[set.name] or {}
	local versions = {}
	for key, data in pairs(Store(set)) do
		local shadow = sync.shadows[key]
		local busy = sync.dirty[key] or waiting[key] ~= nil
			or (shadow and (shadow.pending or now - (shadow.sentAt or 0) < QUIET_BEFORE_CHECK))
		if not state.mirrors[key] and not theirs[key] and not busy then
			local held = type(have[key]) == "table" and have[key] or nil
			local current = Util.ContentHash(data)
			if Matches(set, key, data, held, versions) then
				sync.recheck[key] = nil
				if not shadow then
					shadow = { rev = held and tonumber(held.r) or 0, data = Util.Copy(data) }
					sync.shadows[key] = shadow
				end
				shadow.v = VersionOf(set, key)
			elseif sync.recheck[key] == current then
				-- A full copy of exactly this data already went over and still doesn't match:
				-- something in the packing, not drift. Sending it again wouldn't help.
				Util.Debug(("%s %s still differs on %s's side after a full copy; not sending it again"):format(set.name,
					key, peer.name))
			else
				Util.Debug(("%s %s differs on %s's side; sending a full copy"):format(set.name, key, peer.name))
				sync.recheck[key] = current
				QueueSnapshot(peer, set, key, held and tonumber(held.r) or (shadow and shadow.rev) or 0)
			end
		end
	end
	SendVersions(peer, set, versions)
end

-- Our copies of these characters match the owner's; it tells us which version that is.
function documents.same(peer, set, doc)
	for key, version in pairs(type(doc.v) == "table" and doc.v or {}) do
		local mirror = set.spec.state.mirrors[key]
		if mirror and mirror.partner == peer.id then
			mirror.v = tonumber(version)
		end
	end
end

-- The partner's copies of other accounts' characters. We wait a little before asking for any: the
-- owner may be about to link with us, and other partners may hold newer ones.
function documents.offer()
	FetchSoon()
end

function documents.fetch(peer, set, doc)
	for _, key in ipairs(type(doc.keys) == "table" and doc.keys or {}) do
		if type(key) == "string" and set.spec.state.mirrors[key] then
			if IsInInstance() then
				DeferredFor(peer.id, set)[key] = 0
			else
				SendRelay(peer, set, key)
			end
		end
	end
end

-- A third account's character, passed on by a partner. By now its owner may be connected, or have
-- sent something newer: then we don't need it.
function documents.relay(_, set, doc)
	local key = doc.key
	if not Wants(set, doc.o, key, doc.v) or (set.spec.Valid and not set.spec.Valid(doc.data)) then
		return
	end
	local mirrors = set.spec.state.mirrors
	local old = mirrors[key]
	Store(set)[key] = doc.data
	mirrors[key] = { partner = doc.o, rev = (old and old.rev or 0) + 1, v = doc.v, updated = tonumber(doc.u) or time() }
	Mirrored(set, key)
end

function documents.snap(peer, set, doc)
	if not Accepts(peer, set, doc.key) or (set.spec.Valid and not set.spec.Valid(doc.data)) then
		return
	end
	Store(set)[doc.key] = doc.data
	set.spec.state.mirrors[doc.key] = { partner = peer.id, rev = tonumber(doc.r) or 0, v = tonumber(doc.v), updated = time() }
	SyncState(peer, set).asked[doc.key] = nil
	Mirrored(set, doc.key)
end

function documents.delta(peer, set, doc)
	if not Accepts(peer, set, doc.key) or type(doc.c) ~= "table" then
		return
	end
	local mirror = set.spec.state.mirrors[doc.key]
	local data = Store(set)[doc.key]
	if not (mirror and data and mirror.partner == peer.id and mirror.rev == doc.b) then
		-- Our copy is out of step (or was deleted): ask once for a full one.
		local asked = SyncState(peer, set).asked
		if not asked[doc.key] then
			asked[doc.key] = true
			Util.Debug(("copy of %s %s is out of step; asking for a full one"):format(set.name, doc.key))
			Comms.SendDocument(peer.name, { t = "need", ds = set.name, keys = { doc.key } })
		end
		return
	end
	Util.Apply(data, doc.c)
	mirror.rev = doc.r
	mirror.v = tonumber(doc.v)
	mirror.updated = time()
	Mirrored(set, doc.key)
end

function documents.need(peer, set, doc)
	local store, mirrors = Store(set), set.spec.state.mirrors
	for _, key in ipairs(type(doc.keys) == "table" and doc.keys or {}) do
		if type(key) == "string" and not mirrors[key] and store[key] then
			local shadow = SyncState(peer, set).shadows[key]
			QueueSnapshot(peer, set, key, shadow and shadow.rev or 0)
		end
	end
end

-- Documents for a dataset that isn't registered here are dropped, except the manifest: it's
-- kept, so the dataset can answer it if its addon registers later in the session.
function Link.OnDocument(sender, doc)
	local peer = peers[peerIdByNorm[Util.Norm(sender)] or ""]
	if peer and doc.t == "names" then
		LearnNames(peer, doc.names)
		return
	end
	local handler = peer and type(doc.t) == "string" and documents[doc.t]
	if not handler or type(doc.ds) ~= "string" then
		return
	end
	peer.lastDoc = GetTime()
	if doc.t == "manifest" then
		peer.manifests[doc.ds] = doc
	elseif doc.t == "offer" and type(doc.by) == "table" then
		peer.offers[doc.ds] = doc.by -- also for a dataset that registers here later
	end
	local set = datasets[doc.ds]
	if set then
		handler(peer, set, doc)
	end
end

---------------------------------------------------------------------------------------------
-- Pairing.

local confirm

local function Titles()
	local titles = {}
	for _, name in ipairs(order) do
		titles[#titles + 1] = datasets[name].spec.title or name
	end
	return titles
end

-- Pairing requests waiting for the popup, oldest first: { norm, name, expires, onAccept, onDecline }.
-- With several accounts asking at once, their popups come one after another.
local confirmQueue = {}
local ShowNextConfirm

local function ConfirmFrame()
	if not confirm then
		confirm = CreateFrame("Frame", "AccountLinkPairConfirm", UIParent)
		confirm:SetSize(380, 150)
		confirm:SetPoint("TOP", 0, -160)
		confirm:SetFrameStrata("DIALOG")
		confirm:SetToplevel(true)
		confirm:EnableMouse(true)
		confirm:Hide()
		CreateFrame("Frame", nil, confirm, "DialogBorderTemplate")
		confirm.Text = confirm:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		confirm.Text:SetPoint("TOP", 0, -22)
		confirm.Text:SetWidth(330)
		confirm.Accept = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
		confirm.Accept:SetSize(120, 24)
		confirm.Accept:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -6, 18)
		confirm.Accept:SetText("Pair")
		confirm.Accept:SetScript("OnClick", function()
			local request = confirm.request
			confirm.answered = true
			confirm:Hide()
			request.onAccept()
		end)
		confirm.Decline = CreateFrame("Button", nil, confirm, "UIPanelButtonTemplate")
		confirm.Decline:SetSize(120, 24)
		confirm.Decline:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 6, 18)
		confirm.Decline:SetText("Not now")
		confirm.Decline:SetScript("OnClick", function()
			confirm:Hide()
		end)
		-- Closing it any other way (Escape, the timeout) counts as declining. Then the next request.
		confirm:SetScript("OnHide", function()
			if confirm.timer then
				confirm.timer:Cancel()
				confirm.timer = nil
			end
			local request = confirm.request
			confirm.request = nil
			if request and not confirm.answered then
				confirm.answered = true
				request.onDecline()
			end
			ShowNextConfirm()
		end)
		table.insert(UISpecialFrames, confirm:GetName())
	end
	return confirm
end

function ShowNextConfirm()
	if confirm and confirm:IsShown() then
		return
	end
	while confirmQueue[1] do
		local request = table.remove(confirmQueue, 1)
		local left = request.expires - GetTime()
		if left > 0 then -- else the asker gave up waiting while earlier popups were open
			local frame = ConfirmFrame()
			frame.request = request
			frame.answered = false
			local titles = Titles()
			frame.Text:SetText(("%s wants to pair your accounts, so both share data about your characters with each other%s.\n\nPair with that account?")
				:format(request.name, #titles > 0 and (" (" .. table.concat(titles, ", ") .. ")") or ""))
			frame:Show()
			frame.timer = C_Timer.NewTimer(left, function()
				frame:Hide()
			end)
			return
		end
	end
end

-- True while a pairing request from this character waits for our answer.
local function Asking(norm)
	if confirm and confirm:IsShown() and confirm.request and confirm.request.norm == norm then
		return true
	end
	for _, request in ipairs(confirmQueue) do
		if request.norm == norm then
			return true
		end
	end
	return false
end

local function ShowPairConfirm(name, onAccept, onDecline)
	local norm = Util.Norm(name)
	-- A newer request from the same character replaces its older one, which nobody waits for now.
	if confirm and confirm:IsShown() and confirm.request and confirm.request.norm == norm then
		confirm.answered = true
		confirm:Hide()
	end
	for i = #confirmQueue, 1, -1 do
		if confirmQueue[i].norm == norm then
			table.remove(confirmQueue, i)
		end
	end
	-- A little under the asker's own timeout, so a late click can't pair only this side.
	confirmQueue[#confirmQueue + 1] = { norm = norm, name = name, expires = GetTime() + PAIR_TIMEOUT - 5,
		onAccept = onAccept, onDecline = onDecline }
	ShowNextConfirm()
end

local control = {}

-- A ping: some partner account is looking for us.
function control.P(sender, _, body)
	local partnerId, boot = body:match("^(%w+):?(%w*)$")
	if not partnerId or partnerId == db.accountId or not db.partners[partnerId] then
		return
	end
	local norm = Util.Norm(sender)
	local peer = peers[partnerId]
	local samePeer = peer and peer.norm == norm
	-- Both sides ping at login, and messages arrive out of order, so a ping can come from the
	-- very load we already have a session with, sent before it heard from us. The session
	-- stands; an introduction without a reply wanted lets their side start it too, in case
	-- ours went missing.
	local crossed = samePeer and boot ~= "" and boot == peer.boot
	if samePeer and not crossed then
		EndSession(partnerId) -- a new load of their UI (a reload, say): start over
	end
	if lastIntro[norm] and GetTime() - lastIntro[norm] < INTRO_COOLDOWN then
		return
	end
	lastIntro[norm] = GetTime()
	SendIntro(partnerId, sender, not crossed)
end

-- An introduction: the sender proves it's on a paired account, and may ask us to do the same.
function control.I(sender, channel, body)
	if channel ~= "WHISPER" then
		return
	end
	local partnerId, proof, wantReply, boot = body:match("^(%w+):([%d%.]+):(%d):?(%w*)$")
	local partner = partnerId and db.partners[partnerId]
	if not partner then
		return
	end
	if proof ~= Proof(partner.secret, sender, MyName()) then
		Util.Debug("ignored an introduction from " .. sender .. " with the wrong proof")
		return
	end
	local peer = peers[partnerId]
	if wantReply == "1" or not (peer and peer.norm == Util.Norm(sender)) then
		StartSession(partnerId, sender)
	end
	peers[partnerId].boot = boot -- which load of their UI this session is with
	if wantReply == "1" then
		SendIntro(partnerId, sender, false)
	end
end

-- Keeps a new pairing secret. The characters already known from an earlier pairing with that
-- account stay, so /alink pair still knows them.
local function SavePairing(partnerId, secret, name)
	local old = db.partners[partnerId]
	local characters = old and old.characters or {}
	characters[Util.Norm(name)] = name
	db.partners[partnerId] = { secret = secret, characters = characters, paired = time() }
end

-- A pairing request; only a click on the popup answers it.
function control.PQ(sender, channel, body)
	if channel ~= "WHISPER" then
		return
	end
	local partnerId, nonce = body:match("^(%w+):(%w+)$")
	if not partnerId or partnerId == db.accountId then
		return
	end
	local norm = Util.Norm(sender)
	-- Both asked each other at once (/alink pair on both): one popup is enough. Both sides keep
	-- the request from the lower account id, so the two never end up with different secrets.
	if pendingPairs[norm] then
		if db.accountId < partnerId then
			return
		end
		pendingPairs[norm] = nil
	end
	ShowPairConfirm(sender, function()
		local secret = Util.RandomString(24)
		SavePairing(partnerId, secret, sender)
		Comms.SendControl("WHISPER", sender, ("PA:%s:%s:%s"):format(db.accountId, nonce, secret))
		Util.Print("paired with " .. sender .. "'s account")
	end, function()
		Comms.SendControl("WHISPER", sender, "PD:" .. nonce)
	end)
end

-- Our pairing request was accepted: keep the secret and introduce ourselves.
function control.PA(sender, channel, body)
	local norm = Util.Norm(sender)
	local pending = pendingPairs[norm]
	if channel ~= "WHISPER" or not pending then
		return
	end
	local partnerId, nonce, secret = body:match("^(%w+):(%w+):(%w+)$")
	if not partnerId or nonce ~= pending.nonce or GetTime() > pending.expires then
		return
	end
	pendingPairs[norm] = nil
	SavePairing(partnerId, secret, sender)
	Util.Print("paired with " .. sender .. "'s account")
	SendIntro(partnerId, sender, true)
end

function control.PD(sender, _, body)
	for norm, pending in pairs(pendingPairs) do
		if pending.nonce == body then
			pendingPairs[norm] = nil
			Util.Print(sender .. " declined pairing")
		end
	end
end

function Link.OnControl(kind, body, sender, channel)
	local handler = ready and control[kind]
	if handler then
		handler(sender, channel, body)
	end
end

---------------------------------------------------------------------------------------------
-- API for other addons

function AccountLink.Register(name, spec)
	if type(name) ~= "string" or type(spec) ~= "table" or type(spec.state) ~= "table" or type(spec.Store) ~= "function"
		or type(spec.CurrentKey) ~= "function" then
		error("Usage: AccountLink.Register(name, { state = table, Store = function, CurrentKey = function, ... })", 2)
	end
	if datasets[name] then
		error("AccountLink: dataset " .. name .. " is already registered", 2)
	end
	local state = spec.state
	state.owned = state.owned or {}
	state.mirrors = state.mirrors or {}
	state.stamps = state.stamps or {}
	local current = spec.CurrentKey()
	if current then
		state.owned[current] = true
		state.mirrors[current] = nil
	end
	local set = { name = name, spec = spec }
	datasets[name] = set
	order[#order + 1] = name
	if current then
		Stamp(set, current).touched = true -- logging in alone may have changed it
	end
	-- Sessions already running learn about it now.
	for _, peer in pairs(peers) do
		SendManifest(peer, set)
		SendOffer(peer, set)
		if peer.manifests[name] then
			documents.manifest(peer, set, peer.manifests[name])
		end
		if peer.offers[name] then
			FetchSoon()
		end
	end
end

function AccountLink.Changed(name, key)
	local set = datasets[name]
	if set and type(key) == "string" and not set.spec.state.mirrors[key] then
		Stamp(set, key).touched = true -- kept in the saved variables, for when nobody is connected
		for _, peer in pairs(peers) do
			SyncState(peer, set).dirty[key] = true
		end
		FlushSoon()
	end
end

-- Returns true if a partner was connected to ask.
function AccountLink.Resync(name)
	local any = false
	for _, peer in pairs(peers) do
		for _, setName in ipairs(order) do
			if not name or name == setName then
				SendManifest(peer, datasets[setName], true)
			end
		end
		any = true
	end
	return any
end

-- Takes over a pairing made by an older version of an addon (SyndicatorSync before AccountLink),
-- so the accounts don't have to pair again. Only while AccountLink has no pairing of its own.
function AccountLink.Adopt(accountId, partners)
	if not db or next(db.partners) or type(accountId) ~= "string" or type(partners) ~= "table" or not next(partners) then
		return false
	end
	db.accountId = accountId
	db.partners = partners
	return true
end

-- The paired account a character belongs to, if we've seen it on one.
local function PartnerOf(norm)
	if peerIdByNorm[norm] then
		return peerIdByNorm[norm]
	end
	for partnerId, partner in pairs(db.partners) do
		if partner.characters[norm] then
			return partnerId
		end
	end
end

local function RequestPair(target)
	local nonce = Util.RandomString(8)
	pendingPairs[Util.Norm(target)] = { nonce = nonce, expires = GetTime() + PAIR_TIMEOUT }
	Comms.SendControl("WHISPER", target, ("PQ:%s:%s"):format(db.accountId, nonce))
end

-- Asks everyone online in the party who isn't on a paired account yet. Someone who already
-- asked us is left to their popup.
local function PairParty()
	local asked, waiting, paired = {}, {}, 0
	for i = 1, GetNumSubgroupMembers() do
		local unit = "party" .. i
		local name = Util.FullUnitName(unit)
		local connected = UnitIsConnected(unit)
		if name and (Util.IsHidden(connected) or connected) then
			local norm = Util.Norm(name)
			if PartnerOf(norm) then
				paired = paired + 1
			elseif Asking(norm) then
				waiting[#waiting + 1] = name
			else
				RequestPair(name)
				asked[#asked + 1] = name
			end
		end
	end
	if #asked > 0 then
		Util.Print(("asked %s to pair; accept the popup on each of those clients"):format(table.concat(asked, ", ")))
	end
	if #waiting > 0 then
		Util.Print(("%s asked you first; answer the popup here"):format(table.concat(waiting, ", ")))
	end
	if #asked == 0 and #waiting == 0 then
		Util.Print(paired > 0 and "already paired with everyone in your party"
			or "nobody to pair with: group with your other accounts' characters first")
	end
end

function AccountLink.Pair(name)
	if not ready then
		Util.Print("still loading; try again in a moment")
		return
	end
	if not name or name == "" then
		PairParty()
		return
	end
	local target = Util.CompleteName(name)
	if Asking(Util.Norm(target)) then
		Util.Print(target .. " asked you first; answer the popup here")
		return
	end
	RequestPair(target)
	Util.Print(("asked %s to pair; accept the popup on that client"):format(target))
end

function AccountLink.Unpair()
	for partnerId in pairs(db.partners) do
		EndSession(partnerId)
	end
	wipe(db.partners)
	Util.Print("unpaired")
end

function AccountLink.ToggleDebug()
	db.debug = not db.debug
	Util.Print("details " .. (db.debug and "shown" or "hidden"))
	return db.debug
end

local function Age(seconds)
	if seconds < 60 then
		return "just now"
	elseif seconds < 3600 then
		return math.floor(seconds / 60) .. " min ago"
	elseif seconds < 86400 then
		return math.floor(seconds / 3600) .. " h ago"
	end
	return math.floor(seconds / 86400) .. " days ago"
end
AccountLink.Age = Age

function AccountLink.PrintStatus()
	if not next(db.partners) then
		Util.Print("not paired. Group with your other accounts' characters and type /alink pair")
	end
	for partnerId, partner in pairs(db.partners) do
		local names = {}
		for _, name in pairs(partner.characters) do
			names[#names + 1] = name
		end
		table.sort(names)
		local peer = peers[partnerId]
		Util.Print(("paired with %s; %s"):format(table.concat(names, ", "),
			peer and ("linked with " .. peer.name) or "not connected (it connects when one of its characters is online)"))
	end
	local lines = {}
	for _, name in ipairs(order) do
		local count = 0
		for _ in pairs(datasets[name].spec.state.mirrors) do
			count = count + 1
		end
		lines[#lines + 1] = ("%s (%d %s held)"):format(datasets[name].spec.title or name, count,
			count == 1 and "copy" or "copies")
	end
	Util.Print("shared: " .. (#lines > 0 and table.concat(lines, ", ") or "nothing yet; no addon has registered"))
	local waiting = Comms.QueueLength()
	if waiting > 0 then
		Util.Print(waiting .. " messages waiting to be sent")
	end
end

---------------------------------------------------------------------------------------------
-- Commands.

local function Help()
	Util.Print("/alink - status")
	Util.Print("/alink pair - pair with every account in your party you aren't paired with yet")
	Util.Print("/alink pair <name> - pair with that character's account (full name unless you're grouped)")
	Util.Print("/alink resync - ask your other accounts to send fresh copies of everything")
	Util.Print("/alink unpair - stop sharing with all your other accounts")
	Util.Print("/alink debug - show or hide details of what's sent")
end

SLASH_ACCOUNTLINK1 = "/alink"
SlashCmdList.ACCOUNTLINK = function(message)
	if not ready then
		Util.Print("still loading; try again in a moment")
		return
	end
	local command, rest = message:match("^%s*(%S*)%s*(.-)%s*$")
	command = command:lower()
	if command == "" or command == "status" then
		AccountLink.PrintStatus()
	elseif command == "pair" then
		AccountLink.Pair(rest)
	elseif command == "resync" then
		Util.Print(AccountLink.Resync() and "asked for fresh copies" or "not connected to the other account right now")
	elseif command == "unpair" then
		AccountLink.Unpair()
	elseif command == "debug" then
		AccountLink.ToggleDebug()
	else
		Help()
	end
end

---------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function(_, event, ...)
	if event == "CHAT_MSG_ADDON" then
		if ready then
			Comms.OnMessage(...)
		end
	elseif event == "ADDON_LOADED" then
		if ... == "AccountLink" then
			InitDB() -- before the addons that depend on it load, so they can adopt an old pairing
		end
	elseif event == "PLAYER_LOGIN" then
		C_ChatInfo.RegisterAddonMessagePrefix(Util.PREFIX)
		ready = true
		local name = MyName()
		db.own[Util.Norm(name)] = name
		local function Look()
			Ping()
			CallPartners()
		end
		C_Timer.After(3, Look)
		C_Timer.NewTicker(PING_INTERVAL, Look)
		C_Timer.NewTicker(CHECK_TICK, CheckPeers)
	elseif event == "GROUP_ROSTER_UPDATE" then
		if ready and not rosterTimer then
			rosterTimer = C_Timer.NewTimer(3, function()
				rosterTimer = nil
				Ping()
			end)
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		if ready then
			SendDeferred()
		end
	end
end)
