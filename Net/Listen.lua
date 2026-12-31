-- Wuber's channel, beside Wyft's own (Net.Channels). Wuber drivers are heard there, and what Wyft says on its own channel is
-- said once there too (Net.Transport), so Wuber riders and older Wyft versions still find Wyft drivers. Nothing that goes wrong
-- on it touches Wyft's own channel: a change to Wuber's cannot cut Wyft users off from each other.
-- Wuber's players walk a list of names (WuberRide, WuberLift, WuberRoad, ... and the faction's letter, then the same with a 2, a 3): one who is not let in, or
-- whose messages do not arrive, goes on to the next, and tries the first again later. Wyft follows them, and as they do is on two
-- names at once: one it speaks on, and the next one, only listened to (ear), so players who had to move on are heard too.
local _, W = ...

local WAIT = 20         -- s a message may wait for the join of Wuber's channel
local JOIN_WAIT = 9     -- s a join has to be answered in
local SILENT = 15       -- s for a message of ours to come back, or anybody else's to be heard...
local SILENT_SENDS = 2  -- ...and how many have to go unheard before the name is left
local SKIP, SKIP_MAX = 300, 1800 -- s a name that failed is passed over, doubling up to the second
local VOICE_KEEP = 600  -- s a Wuber driver's word on where they speak counts
local PLACES = 36       -- names of Wuber's list looked at (it never ends: three rounds of the words)
local LOG_MAX = 400     -- what became of each join is kept in the saved file, the newest so many
local VOICES = 2        -- drivers who have to name the same place before a rider goes there
local EAR_ROOM, EAR_MAX = 15, 17 -- of the game's 20 channels: the second name is joined with this many taken at most, and left over that many

local waiting = {}      -- kind -> { at, args }
local place = 1         -- the place in Wuber's walk of the name in use
local askedAt           -- when its join was asked (nil: not asked, or in it)
local inSaid = false     -- "in" is logged for this join
local ear, earAt        -- the place of the second name, and when its join was asked
local unheard, firstUnheard = 0, nil -- our messages there that nobody has been heard after
local skip = {}         -- lower name -> { untilT, wait }
local voices = {}       -- driver key -> { place, at }

local function words() return W.Mod("Net.Channels").CHK.WORDS end

local function nameAt(i)
	local f = W.Str(W.Faction and W.Faction() or "")
	f = f and f:sub(1, 1):upper()
	if f ~= "H" and f ~= "A" then return nil end
	local w = words()
	local round = math.floor((i - 1) / #w)
	return "Wuber" .. w[(i - 1) % #w + 1] .. f .. (round > 0 and round + 1 or "")
end

-- Kept for a look at why Wuber's channels fail a player (never sent, nothing reads it): e the event, n the name.
function W.WuberLog(e, n, why)
	if type(W.db) ~= "table" then return end
	local log = W.db.wuberLog
	if type(log) ~= "table" then log = {} W.db.wuberLog = log end
	while #log >= LOG_MAX do table.remove(log, 1) end
	log[#log + 1] = { at = time(), e = e, n = n, why = why }
end

local function bare(name)
	name = W.Str(name)
	return name and (name:lower():gsub("^%d+%.%s*", "")) or nil
end

-- The name of Wuber's walk in use now, and its place there.
function W.WuberChannel() return nameAt(place), place end

-- Whether it is any name of Wuber's walk (this faction's): one just left still has messages on the way.
function W.IsWuberChannel(name)
	name = bare(name)
	if not name or name:sub(1, 5) ~= "wuber" then return false end
	for i = 1, PLACES do
		local n = nameAt(i)
		if n and n:lower() == name then return true end
	end
	return false
end

local function current(name)
	local mine = nameAt(place)
	return mine ~= nil and bare(name) == mine:lower()
end

local function listed(name)
	local ok, id = pcall(GetChannelName, name)
	return ok and type(id) == "number" and id > 0
end

-- In it, not only listed: a name that refused the player can stay in the game's list, marked there (its third value).
local function joined(name)
	if not listed(name) then return false end
	local res = { pcall(GetChannelList) }
	for i = 2, res[1] and table.maxn(res) or 0, 3 do
		if bare(res[i + 1]) == name:lower() then return res[i + 2] ~= true end
	end
	return true
end

-- (never while the Wuber addon runs and needs it; in a fight the next look does it)
local function leave(name)
	if W.InCombat and W.InCombat() == true then return end
	if listed(name) and LeaveChannelByName and not C_AddOns.IsAddOnLoaded("Wuber") then pcall(LeaveChannelByName, name) end
end

local function skipped(i)
	local n = nameAt(i)
	local s = n and skip[n:lower()]
	return s ~= nil and GetTime() < s.untilT
end

local function useplace(i)
	if i == place then return end
	place, askedAt, unheard, firstUnheard = i, nil, 0, nil -- (the name before it: W.ListenWuber leaves it, or listens on there)
	if ear == i then ear, earAt = nil, nil end
end

local function taken()
	local ok, n = pcall(function() return select("#", GetChannelList()) / 3 end)
	return ok and n or 0
end

-- The second name's place: for a rider the one most drivers name beside the first, else the next that works; nil with the chat list full.
local function second(count)
	if taken() > (ear and joined(nameAt(ear)) and EAR_MAX or EAR_ROOM) then return nil end
	local best
	for i = 1, PLACES do
		local n = count[i] or 0
		if i ~= place and not skipped(i) and n >= VOICES and (not best or n > count[best] or n == count[best] and i == ear) then best = i end
	end
	if best then return best end
	for step = 1, PLACES - 1 do
		local i = (place + step - 1) % PLACES + 1
		if not skipped(i) then return i end
	end
	return nil
end

-- The place to be on. An open driver: the first name that works, as Wuber's drivers do. A rider: where most of Wuber's drivers say
-- they speak, else the same. Every name passed over: stays where it is.
local function wanted()
	local slots, count = W.Mod("Net.ChannelSlots"), {}
	if not (slots.tester and slots.tester()) then
		local best
		for key, v in pairs(voices) do
			if GetTime() - v.at > VOICE_KEEP then voices[key] = nil
			elseif not skipped(v.place) then count[v.place] = (count[v.place] or 0) + 1 end
		end
		for i = 1, PLACES do
			local n = count[i] or 0
			if n >= VOICES and (not best or n > count[best] or n == count[best] and i == place) then best = i end
		end
		if best then return best, count end
	end
	for i = 1, PLACES do
		if not skipped(i) then return i, count end
	end
	return place, count
end

local function pass(n, why, kind)
	W.WuberLog(why, n, kind)
	local s = skip[n:lower()]
	local again = s ~= nil and GetTime() - s.untilT < SKIP_MAX -- (one that failed long ago starts over)
	local wait = again and math.min(s.wait * 2, SKIP_MAX) or SKIP
	skip[n:lower()] = { untilT = GetTime() + wait, wait = wait }
	leave(n) -- (a refused name may stay in the game's list)
end

local function failed(why, kind)
	local n = nameAt(place)
	if not n then return end
	pass(n, why, kind)
	askedAt, unheard, firstUnheard = nil, 0, nil
	useplace((wanted()))
end

-- Whether a name of Wuber's list does not work for this player just now (Net.ChannelSpread).
function W.WuberTrouble()
	for i = 1, PLACES do if skipped(i) then return true end end
	return false
end

-- The game did not let the player into this name. Returns whether it was one of the two in use.
function W.WuberRefused(name, kind)
	local second = ear and nameAt(ear)
	if second and bare(name) == second:lower() then
		pass(second, "refused", kind)
		ear, earAt = nil, nil
	elseif current(name) then
		failed("refused", kind)
	else
		return false
	end
	W.After(1, W.ListenWuber)
	return true
end

-- Net.Base: a copy went there (accepted), or came back with "not in that channel".
function W.WuberSent(name, accepted)
	if not current(name) then return end
	if accepted then
		unheard, firstUnheard = unheard + 1, firstUnheard or GetTime()
	elseif not (askedAt and GetTime() - askedAt < JOIN_WAIT) then -- (else sent before the join was answered)
		W.WuberRefused(name, "not in that channel")
	end
end

-- Net.Inbox: a message came over it, ours or another player's: the name works.
function W.WuberHeard(name)
	if not current(name) then return end -- (the second name is never one passed over)
	unheard, firstUnheard = 0, nil
	skip[bare(name)] = nil
end

-- Net.ChannelScale: a Wuber driver said which place of Wuber's walk they speak on.
function W.WuberNamed(key, i)
	if key and i and i >= 1 and i <= PLACES and i == math.floor(i) then voices[key] = { place = i, at = GetTime() } end
end

-- The channel to send a copy on, else nil. The message is kept a moment when the join has not taken yet.
function W.WuberCopyOn(kind, args)
	local name = W.WuberChannel()
	if not name then return nil end
	if joined(name) then return name end
	waiting[kind == "X" and "D" or kind] = { at = GetTime(), kind = kind, args = args }
	return nil
end

local function listenToo(t)
	local name, join = ear and nameAt(ear), JoinTemporaryChannel or JoinChannelByName
	if not name or not join then return end
	if joined(name) then
		if earAt then W.WuberLog("in", name) end
		earAt = nil
	else
		if not earAt then W.WuberLog("asked", name) end
		earAt = earAt or t
		pcall(join, name)
	end
	if W.HideChannel then W.HideChannel(name) end
end

-- Whether Wyft wants the driver channels now: its own are joined, or it would be on them if they let it in (an open driver, an open
-- window, and a little after). So Wuber's go on when Wyft's own fail.
local function inUse()
	if W.OnNetwork() then return true end
	local slots = W.Mod("Net.ChannelSlots")
	return slots.on ~= nil and slots.on() == true and slots.inUse ~= nil and slots.inUse() == true
end

-- Whether what is said on Wuber's channel goes out now.
function W.OnWuber()
	local name = nameAt(place)
	return name ~= nil and joined(name) and inUse()
end

-- In while Wyft is in use, out when it is not any more (never out while the Wuber addon runs and needs it).
function W.ListenWuber()
	if not nameAt(place) then return end
	if not inUse() then
		waiting, voices, askedAt, unheard, firstUnheard, ear, earAt = {}, {}, nil, 0, nil, nil, nil
		for i = 1, PLACES do leave(nameAt(i)) end
		return
	end
	if W.InBattleground and W.InBattleground() then return end
	local t = GetTime()
	if not joined(nameAt(place)) and askedAt and t - askedAt >= JOIN_WAIT and not (W.FreeChannelSlots and W.FreeChannelSlots() == 0) then
		failed("no answer") -- (no answer; with the chat list full no name would take, so it says nothing about this one)
	elseif unheard >= SILENT_SENDS and t - firstUnheard >= SILENT then
		failed("silent")
	else
		useplace((wanted()))
	end
	local name = nameAt(place)
	if ear and not joined(nameAt(ear)) and earAt and t - earAt >= JOIN_WAIT then pass(nameAt(ear), "no answer") end
	local _, count = wanted()
	local to = second(count)
	if to ~= ear then ear, earAt = to, nil end
	for i = 1, PLACES do if i ~= place and i ~= ear then leave(nameAt(i)) end end -- (a join answered after it was given up, too)
	if joined(name) then
		if askedAt and not inSaid then W.WuberLog("in", name) inSaid = true end
		askedAt = askedAt and t - askedAt < JOIN_WAIT and askedAt or nil
		if next(waiting) then
			local due = waiting
			waiting = {}
			if W.HideChannel then W.HideChannel(name) end
			for _, m in pairs(due) do
				if t - m.at <= WAIT then W.CopyToWuber(m.kind, unpack(m.args, 1, m.args.n)) end
			end
		end
		return listenToo(t) -- (the second name only once the first has taken: never two joins at one look)
	end
	if skipped(place) then return end -- (every name failed: the first whose time is up is tried next)
	local join = JoinTemporaryChannel or JoinChannelByName
	if join then
		if not askedAt then W.WuberLog("asked", name) inSaid = false end
		askedAt = askedAt or t
		pcall(join, name)
	end
	if W.HideChannel then W.HideChannel(name) end
end

W.On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, chanString, _, _, _, _, chanBase)
	kind = W.Str(kind)
	if kind ~= "NOT_ALLOWED_IN_CHANNEL" and kind ~= "BANNED" and kind ~= "WRONG_PASSWORD" then return end
	chanBase = W.Str(chanBase)
	W.WuberRefused(chanBase and chanBase ~= "" and chanBase or chanString, kind)
end)
-- (a password was set on it: the game's box asking for it is closed, as for Wyft's own names)
W.On("CHANNEL_PASSWORD_REQUEST", function(name)
	if not W.WuberRefused(name, "PASSWORD") or not StaticPopup_Hide then return end
	local function close()
		if W.InCombat and W.InCombat() then
			if W.AfterCombat then W.AfterCombat(close) end
			return
		end
		pcall(StaticPopup_Hide, "CHAT_CHANNEL_PASSWORD", name)
	end
	close()
	W.After(0, close)
end)
W.Listen("NETWORK", function(on)
	if not on then return end
	W.ListenWuber()
	W.After(2, W.ListenWuber) -- (the join takes a moment; then what waited goes)
	W.After(5, W.ListenWuber)
end)
W.OnLogin(function() W.Every(10, W.ListenWuber) end)
