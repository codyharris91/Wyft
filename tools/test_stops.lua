-- The backup channels ("stops", Net.ChannelSpread) against a stub WoW API: they are found, answered on and left again, whatever
-- Wuber does with its own channels.
-- usage: lua5.1 tools/test_stops.lua
local dir, toc = arg[1] or ".", arg[2] or "Wyft.toc"
local stub
stub = setmetatable({}, {
	__index = function() return stub end, __call = function() return stub end, __newindex = function() end,
	__concat = function() return "" end, __add = function() return 0 end, __sub = function() return 0 end,
	__mul = function() return 0 end, __div = function() return 0 end, __unm = function() return 0 end,
	__lt = function() return false end, __le = function() return false end, __len = function() return 0 end,
})
local api = { CreateFrame = true, hooksecurefunc = true, C_Timer = true, C_AddOns = true, C_ChatInfo = true, Enum = true }
setmetatable(_G, { __index = function(_, k)
	if api[k] or k:match("^C_") or k == "UIParent" or k == "GameTooltip" then return stub end
end })
unpack = unpack or table.unpack
bit = { band = function() return 0 end, bor = function() return 0 end, bxor = function() return 0 end, lshift = function() return 0 end, rshift = function() return 0 end }
strsplit = function(sep, s) return s end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
GetTime = function() return 1000 end
time, date = os.time, os.date
GetLocale = function() return "enUS" end
tinsert, wipe = table.insert, function(t) for k in pairs(t) do t[k] = nil end return t end
UISpecialFrames, SlashCmdList, StaticPopupDialogs = {}, {}, {}
format, floor, max, min, abs = string.format, math.floor, math.max, math.min, math.abs
strlower, strupper, strfind, strsub, strlen, strmatch, gsub = string.lower, string.upper, string.find, string.sub, string.len, string.match, string.gsub

local W, failed = {}, 0
local hear = {}
for line in io.lines(dir .. "/" .. toc) do
	local file = line:gsub("\r", ""):match("^([^#].-%.lua)$")
	if file then assert(loadfile(dir .. "/" .. file:gsub("\\", "/")))("Wyft", W) end
	if file and file:find("Runtime%.lua$") then -- (every message the game would hand on comes in here)
		local on = W.On
		W.On = function(event, fn)
			if event == "CHAT_MSG_ADDON" then hear[#hear + 1] = fn end
			return on(event, fn)
		end
	end
end
local function ok(label, good) if not good then failed = failed + 1 end print((good and "ok   " or "FAIL ") .. label) end

local Spread, Slots, Base, Chan = W.Mod("Net.ChannelSpread"), W.Mod("Net.ChannelSlots"), W.Mod("Net.Base"), W.Mod("Net.Channels")
local Beacons = W.Mod("Net.Beacons")
W.db = { bookMaxGold = 10, favs = {}, hidden = {}, chars = {} }
W.net, W.drivers = W.net or {}, {}
local clock, driving, wuberRuns = 100000, false, false
GetTime = function() return clock end
Base.now = GetTime
W.Faction = function() return "A" end
W.InCombat = function() return false end
W.InInstance, W.RideActive = W.InCombat, W.InCombat
W.OnNetwork = function() return true end
W.HideChannel, W.After = function() end, function() end
W.Safe = function(_, f, ...) return f(...) end
W.UI = W.UI or {}
W.UI.IsShown = function() return not driving end
W.CHANNEL_CYCLE_ON = true
Slots.on, Slots.tester = function() return true end, function() return driving end
Base.answered, Base.joinAsked, Base.holdGameNumbers = function() return true end, function() end, function() return false end
C_AddOns = { IsAddOnLoaded = function(name) return name == "Wuber" and wuberRuns end }

-- the game's channel list
local list
local tried
local marked = {} -- names that refused the player and stay in the list
local function start() list, tried = { "General", "Trade" }, {} W.drivers = {} Spread.reset() clock = clock + 10000 Base.fb.joinedAt = clock end
GetChannelList = function()
	local out = {}
	for i = 1, 20 do if list[i] then out[#out + 1] = i out[#out + 1] = list[i] out[#out + 1] = marked[list[i]] == true end end
	return unpack(out)
end
GetChannelName = function(n)
	for i = 1, 20 do if list[i] and list[i]:lower() == tostring(n):lower() then return i, list[i] end end
	return 0
end
local shut = {}
tried = {} -- words whose names let nobody in; joins asked, by word
JoinTemporaryChannel = function(name)
	local word = name:match("^%a-Stop") or "main"
	tried[word] = (tried[word] or 0) + 1
	if shut[word] then return end
	for i = 1, 20 do if not list[i] then list[i] = name return end end
end
LeaveChannelByName = function(name) for i = 1, 20 do if list[i] and list[i]:lower() == name:lower() then list[i] = nil end end end
local function stops(word)
	local n = 0
	for i = 1, 20 do if list[i] and list[i]:lower():find((word or "stop"):lower()) then n = n + 1 end end
	return n
end

-- a question goes out, and comes back a second later
local sent = {}
Beacons.qArgs = function() return {} end
W.SendChannelOn = function(name) sent[#sent + 1] = name return true end
local function run(seconds)
	local most = 0
	for _ = 1, seconds do
		clock = clock + 1
		local due = sent
		sent = {}
		for _, name in ipairs(due) do Spread.sent(name, true) Spread.echo(name) end
		Spread.tick()
		most = math.max(most, stops())
	end
	return most
end

start()
local WUBER, WYFT = "WuberStop", "WyftStop"
for _, word in ipairs({ WUBER, WYFT }) do
	local name = Spread.Name(17, nil, word)
	ok("stops: " .. name .. " is one", name:find("^" .. word .. "A%d+$") ~= nil and Spread.placeOf(name) == 17 and Spread.isName(name))
end
ok("stops: a name of the main channels is none", not Spread.isName("WuberRideA") and not Spread.isName("WyftRideA"))

local most = run(300)
local s = Spread.status().stats
ok(("stops: a rider with an empty list looks (%d looked at, %d worked)"):format(s.joins, s.good), s.good > 20 and s.silent == 0)
ok(("stops: on both sets alike (%d of Wuber's, %d of Wyft's)"):format(tried[WUBER] or 0, tried[WYFT] or 0),
	(tried[WUBER] or 0) > 10 and math.abs((tried[WUBER] or 0) - (tried[WYFT] or 0)) <= 1)
ok("stops: never more than 5 at once (" .. most .. ")", most > 0 and most <= Spread.K.AT_ONCE)
W.drivers = { x = { key = "x", state = "open" } }
run(20)
ok("stops: all left once somebody is listed (" .. stops() .. " still joined)", stops() == 0)

-- a /reload: the game keeps the channels, this file starts over
for _, word in ipairs({ "WuberStopA", "WyftStopA" }) do
	start()
	W.drivers = { x = { key = "x", state = "open" } }
	for i = 3, 7 do list[i] = word .. i end
	list[8] = "MyGuildStop"
	run(40)
	ok("stops: left over " .. word .. " channels are left, the player's own is not (" .. stops() .. ")", stops() == 1 and list[8] == "MyGuildStop")
end

-- one set gone (Wuber renames its channels, or locks them): the other goes on as if nothing were
for _, gone in ipairs({ WUBER, WYFT }) do
	local other = gone == WUBER and WYFT or WUBER
	start()
	shut = { [gone] = true }
	run(300)
	ok(("%s gone: a rider still looks at %s (%d worked)"):format(gone, other, Spread.status().stats.good), Spread.status().stats.good > 20)
	driving = true
	start()
	run(300)
	ok(("%s gone: a driver still stands on %s (%d)"):format(gone, other, stops(other)), stops(other) >= 3 and stops(gone) == 0)
	driving, shut = false, {}
end

-- an open driver stands on both sets for the whole shift, as Wuber's do since 3.0.0
driving = true
start()
run(120)
ok(("driver: on 3 stops of each set (%d and %d)"):format(stops(WUBER), stops(WYFT)), stops(WUBER) == 3 and stops(WYFT) == 3)
run(1800)
ok(("driver: ... and still half an hour later (%d and %d)"):format(stops(WUBER), stops(WYFT)), stops(WUBER) == 3 and stops(WYFT) == 3)
local before = table.concat({ list[3], list[4], list[5], list[6], list[7], list[8] }, ",")
Spread.reset() clock = clock + 100 tried = {}
run(60)
ok("driver: keeps them through a /reload", table.concat({ list[3], list[4], list[5], list[6], list[7], list[8] }, ",") == before and next(tried) == nil)
local trouble = W.WuberTrouble
W.WuberTrouble = function() return true end
run(120)
ok(("driver: more of Wuber's while Wuber's main channel fails (%d and %d)"):format(stops(WUBER), stops(WYFT)), stops(WUBER) >= 6 and stops(WUBER) <= 7 and stops(WYFT) == 3) -- (and one it looks at in passing)
W.WuberTrouble = trouble
start()
for i = 3, 14 do list[i] = "Mine" .. i end
run(120)
ok("driver: 4 of the game's 20 places stay free (" .. 14 + stops() .. " taken)", stops() == 2)
start()
run(120)
driving = false
W.drivers = { x = { key = "x", state = "open" } }
run(60)
ok("driver: leaves them when the shift ends (" .. stops() .. ")", stops() == 0)

-- a driver answers a rider on either set
driving = true
start()
local answered = 0
Beacons.heardWhisperPing = function() answered = answered + 1 end
for i, word in ipairs({ WUBER, WYFT }) do
	Spread.heard("Q", "Rider " .. i, "rider " .. i, { "", "", "", "", "", "", W.VERSION, "ab1" .. i }, Spread.Name(17, nil, word))
	ok("driver: answers a rider on " .. word, answered == i)
end

-- every main channel of Wuber's refuses: Wyft's own is not touched
local mine = W.CHANNEL
for _ = 1, 40 do W.WuberRefused((W.WuberChannel())) clock = clock + 1 end
ok("Wuber gone: Wyft stays on its own channel (" .. W.CHANNEL .. ")", W.CHANNEL == mine and mine:find("^Wyft") ~= nil)

-- the Wuber addon runs too: its stops are its own business, Wyft's go on
driving, wuberRuns = false, true
start()
for i = 3, 5 do list[i] = "WuberStopA" .. i end
run(60)
ok(("Wuber addon runs: hands off its stops (%d), Wyft's go on (%d looked at)"):format(stops(WUBER), tried[WYFT] or 0),
	stops(WUBER) == 3 and not tried[WUBER] and (tried[WYFT] or 0) > 5)
wuberRuns = false

-- Wuber's main channels: one to speak on, the next one listened to as well
local network = true
W.OnNetwork = function() return network end
local inUse = true
Slots.inUse = function() return inUse end
local function mains() local out = {} for i = 1, 20 do if list[i] and W.IsWuberChannel(list[i]) then out[#out + 1] = list[i] end end table.sort(out) return table.concat(out, ",") end
local function look(n) for _ = 1, n or 1 do clock = clock + 10 W.ListenWuber() end end
driving = true
network = false start() W.ListenWuber() network = true clock = clock + 5000
look(3)
ok("main: on Wuber's first two names (" .. mains() .. ")", mains() == "WuberLiftA,WuberRideA" and W.WuberChannel() == "WuberRideA")
W.WuberRefused("WuberLiftA") look(3)
ok("main: the second one refused, the third is listened to (" .. mains() .. ")", mains() == "WuberRideA,WuberRoadA" and W.WuberChannel() == "WuberRideA")
W.WuberRefused("WuberRideA")
ok("main: the first one refused, speaks on the one it is already in (" .. W.WuberChannel() .. ")", W.WuberChannel() == "WuberRoadA" and mains():find("WuberRoadA") ~= nil)
for i = 1, 20 do list[i] = list[i] or i <= 18 and "Mine" .. i or nil end
look(2)
ok("main: a full chat list keeps only the one it speaks on (" .. mains() .. ")", mains() == "WuberRoadA")
inUse, network = false, false W.ListenWuber()
ok("main: all left when Wyft is not in use", mains() == "")

-- Wuber's list of names goes on with numbers when all twelve words are full
inUse, network = true, true
start() clock = clock + 5000
look(1)
for _ = 1, 12 do W.WuberRefused((W.WuberChannel()), "NOT_ALLOWED_IN_CHANNEL") clock = clock + 1 end
look(2)
ok("main: twelve names full, on to the numbered ones (" .. mains() .. ")", mains() == "WuberLiftA2,WuberRideA2" and W.IsWuberChannel("WuberRideA2"))
local log, why = W.db.wuberLog, nil
for _, e in ipairs(log or {}) do if e.n == "WuberRideA" and e.e == "refused" then why = e.why end end
ok("main: why each one failed is kept (" .. tostring(why) .. ")", why == "NOT_ALLOWED_IN_CHANNEL" and #log <= 400)
inUse, network = false, false W.ListenWuber()

-- a name that refused the player stays in the game's list (a /reload keeps it there): it is not one the player is in
inUse, network = true, true
start() clock = clock + 5000
list[3], marked = "WuberRideA", { WuberRideA = true }
look(4)
ok("main: a refused name still listed is passed over (" .. W.WuberChannel() .. ")", W.WuberChannel() == "WuberLiftA")
marked, inUse, network = {}, false, false W.ListenWuber()

-- Wyft's own channel is down: Wuber's go on without it, and a driver is still announced there
inUse = true start() clock = clock + 5000
look(3)
ok("Wyft's channel down: still on Wuber's (" .. mains() .. ")", mains() == "WuberLiftA,WuberRideA")
local out = {}
C_ChatInfo = { SendAddonMessage = function(_, text, _, target) out[#out + 1] = { text = text, on = list[target] } return 0 end }
W.net.cantSend = false
local driverBeacon, open = W.DriverBeacon, true
W.DriverBeacon = function()
	return open and { dest = "Ratchet", mapID = 1413, price = 20000, state = "open", team = 3, seats = 4, queue = 0, service = "" } or nil
end
local queued = W.SendBeacon()
for _ = 1, 3 do clock = clock + 2 W.FlushQueue() end
ok("Wyft's channel down: a driver is announced on Wuber's (" .. tostring(out[1] and out[1].on) .. ")", queued and #out == 1 and out[1].on == "WuberRideA" and out[1].text:find("Ratchet") ~= nil)
out, open = {}, false
clock = clock + 60
W.SendBeacon()
for _ = 1, 3 do clock = clock + 2 W.FlushQueue() end
ok("Wyft's channel down: ... and that they closed", #out == 1 and out[1].on == "WuberRideA" and out[1].text:find("^X") ~= nil)
W.DriverBeacon = driverBeacon
inUse = false W.ListenWuber()
ok("Wyft's channel down: ... and left when Wyft is not in use", mains() == "")

-- one driver heard on every channel there is, and by whisper, is one row in the list, with the newest price
network, inUse, driving, W.myKey = true, true, false, "test rider"
W.db = W.InitDB() -- (a whole saved file: hearing a driver looks at much of it)
start()
local function says(price, chan, on, sender)
	local f = {}
	for i = 1, 27 do f[i] = "" end
	f[1], f[5], f[7], f[11] = "Ratchet", tostring(price), "open", "3.0.3"
	for _, fn in ipairs(hear) do fn(W.PREFIX, W.Encode("D", unpack(f, 1, 27)), chan, sender or "Anita Lift", "", "", 5, on) end
end
local function rows() local n = 0 for _ in pairs(W.drivers) do n = n + 1 end return n end
local routes = { { "CHANNEL", "WyftRideA" }, { "CHANNEL", "WuberRideA" }, { "CHANNEL", "WuberLiftA" }, { "CHANNEL", Spread.Name(5, nil, WUBER) },
	{ "CHANNEL", Spread.Name(5, nil, WYFT) }, { "WHISPER" }, { "CHANNEL", "WuberRideA", "Anita Lift-" .. (GetNormalizedRealmName and "Realm" or "Forever") } }
for i, r in ipairs(routes) do
	clock = clock + 5
	says(20000 + i, r[1], r[2], r[3])
	if i == 1 then ok("list: a driver heard once is listed", rows() == 1) end
end
local row = W.drivers[W.Key("Anita Lift")]
ok("list: heard on 5 channels and by whisper, listed once (" .. rows() .. ")", rows() == 1 and #W.DriverList.Sorted("price") == 1)
ok("list: ... with the newest price (" .. tostring(row and row.price) .. ")", row ~= nil and row.price == 20000 + #routes)
says(15000, "CHANNEL", "WuberRideA", "Cheap Charlie")
says(15000, "CHANNEL", "WyftRideA", "Cheap Charlie")
local sorted = W.DriverList.Sorted("price")
ok("list: another driver is a second row, cheapest first", rows() == 2 and #sorted == 2 and sorted[1].name == "Cheap Charlie")

print(failed == 0 and "ALL OK" or failed .. " FAILED")
os.exit(failed == 0 and 0 or 1)
