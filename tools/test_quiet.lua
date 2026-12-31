-- The extras that are off by default (sounds, effects, things over heads, Stowaways): off once for a player from before,
-- off for a new player, and never switched off again after the player turns one on.
-- usage: lua5.1 tools/test_quiet.lua
local dir = arg[1] or "."
local stub
stub = setmetatable({}, { __index = function() return stub end, __call = function() return stub end, __newindex = function() end })
setmetatable(_G, { __index = function(_, k)
	if k == "CreateFrame" or k == "hooksecurefunc" or k == "UIParent" or k:match("^C_") then return stub end
end })
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
GetTime, time, date = function() return 1000 end, os.time, os.date
GetLocale = function() return "enUS" end
tinsert, format = table.insert, string.format

local W = {}
for line in io.lines(dir .. "/Wyft.toc") do
	local file = line:gsub("\r", ""):gsub("\\", "/"):match("^([^#].-%.lua)$")
	if file then assert(loadfile(dir .. "/" .. file))("Wyft", W) end
	if file == "Core/Stats.lua" then break end
end

local bad = 0
local function check(name, ok) print((ok and "ok   " or "FAIL ") .. name) if not ok then bad = bad + 1 end end
local QUIET = { sound = false, fx = "off", plates = false, emblems = false, ballerShades = false, ballerOthers = false,
	glowMine = false, glowOthers = false, xmasHat = false, ridersWaiting = false, suggestions = false, stowOff = true }
local function quiet(db)
	for k, v in pairs(QUIET) do if db[k] ~= v then return false, k .. " = " .. tostring(db[k]) end end
	return true
end
local function login(saved) WyftDB = saved return W.InitDB() end

local ok, why = quiet(login(nil))
check("a new player starts with the extras off" .. (why and " (" .. why .. ")" or ""), ok)

-- what 1.0.10 saved for everyone
local function old()
	return { sound = true, fx = "full", plates = true, ballerShades = true, ballerOthers = true, glowMine = true, glowOthers = true,
		xmasHat = true, suggestions = true, popupsOff = true, coach = true, progressReady = true, milestones = { first = 10 },
		stow = { found = { cat = 1 } }, favOnline = true, driverSounds = "fares" }
end
local db = login(old())
ok, why = quiet(db)
check("a player from before gets them switched off" .. (why and " (" .. why .. ")" or ""), ok)
check("achievements stay", db.milestones.first ~= nil)
check("the Stowaways collection stays", db.stow.found.cat == 1)
check("favourite notes, flight offers and the clickers board stay on",
	db.favOnline ~= false and db.flightOffers ~= false and db.birdTip ~= false and db.clickersBoard ~= false)
check("the Driver sounds choice stays, for when Sounds is turned on again", db.driverSounds == "fares")

-- the player turns everything on again, the way the switches save it (nil is on for emblems and Stowaways)
local ON = { sound = true, fx = "full", plates = true, ballerShades = true, ballerOthers = true, glowMine = true, glowOthers = true,
	xmasHat = true, ridersWaiting = true, suggestions = true }
for k, v in pairs(ON) do db[k] = v end
db.emblems, db.stowOff = nil, nil
db = login(db)
ok = db.emblems ~= false and db.stowOff ~= true
for k, v in pairs(ON) do ok = ok and db[k] == v end
check("what the player turns on again stays on after a login", ok)
os.exit(bad == 0 and 0 or 1)
