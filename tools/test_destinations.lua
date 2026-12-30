-- From the addon root: lua5.1 tools/test_destinations.lua
-- Drive the actual minute sampler and payment listeners without a game client.
local clock, elapsed = os.time({ year = 2026, month = 4, day = 15, hour = 12 }), 0
date, time = os.date, function(t) if t then return os.time(t) end return clock end
GetTime = function() return elapsed end
local events, places, customer, paused = {}, { "Kargath" }, nil, false
local W = {
	db = { drive = {} }, myKey = "driver",
	Module = function() end, OnLogin = function() end,
	Me = function() return "driver" end, Key = string.lower,
	Listen = function(event, fn)
		events[event] = events[event] or {}
		table.insert(events[event], fn)
	end,
	Fire = function(event, ...)
		for _, fn in ipairs(events[event] or {}) do fn(...) end
	end,
}
assert(loadfile("Drive/Log.lua"))("Wyft", W)
local dr = W.Drive
dr.ShiftCheck = nil
dr.Active = function() return true end
dr.Selling = dr.Active
dr.IsPaused = function() return paused end
dr.ServedPlaces = function() return places end
dr.Dest = function() return places[1] end
dr.Find = function() return customer end
local function advance(n)
	for _ = 1, n do
		elapsed, clock = elapsed + 60, clock + 60
		dr.LogTick()
		dr.LogTick() -- a simultaneous second ticker must not add a minute
	end
end
local function pay(amount, tip, how, mine)
	customer.paid = (customer.paid or 0) + amount
	W.Fire("DRIVE_PAID", "Rider", amount, tip or 0, "driver", mine ~= false, how or "t", customer.price)
end

local log = dr.Log()
log.rides[1] = clock .. ",999999,Rider,Kargath,t,50000,1"
assert(#dr.DestinationEarnings(1) == 0, "legacy history has no station clock")
clock = clock - 60 -- first sample at noon, last at 12:59
dr.LogTick()
advance(30)
customer = { price = 50000 }
pay(50000)
pay(10000, 10000)
paused = true
advance(10)
paused, places = false, { "Gadgetzan" }
customer = { price = 60000 }
pay(60000)
local rows = dr.DestinationEarnings(1)
assert(rows[2].name == "Gadgetzan" and rows[2].rate == nil, "no rate before first minute")
advance(20)
rows = dr.DestinationEarnings(1)
assert(#rows == 2 and rows[1].name == "Gadgetzan" and rows[1].open == 20 and rows[1].rate == 180000)
assert(rows[2].open == 30 and rows[2].rate == 120000 and rows[2].tips == 10000 and rows[2].rides == 1)
assert(dr.LogTotals(dr.LogSince(1)).open == 50, "paused minutes excluded")

places = { "Gadgetzan", "Kargath", "Kargath" }
advance(1)
customer = { station = "Kargath", price = 10000 }
pay(10000, 0, "m")
pay(10000, 10000) -- trade already covered by manual payment
pay(30000, 0, "t", false) -- another cashier
rows = dr.DestinationEarnings(1, "copper")
assert(rows[1].name == "Kargath" and rows[1].open == 31 and rows[2].open == 21)
assert(rows[1].copper == 70000 and rows[1].tips == 10000 and rows[1].rides == 2)
assert(dr.LogTotals(dr.LogSince(1)).open == 51, "parallel stations share one wall clock")
customer = { price = 10000 }
pay(10000)
rows = dr.DestinationEarnings(1)
assert(rows[1].copper + rows[2].copper == 130000, "ambiguous payment not assigned")

places = { "Ratchet" }
customer = { forPlace = "Gadgetzan", price = 10000 }
pay(10000)
rows = dr.DestinationEarnings(1)
assert(#rows == 2 and rows[1].name == "Gadgetzan" and rows[1].copper == 70000, "late payment follows booking")

clock = clock + 2 * 86400
assert(#dr.DestinationEarnings(1) == 0 and #dr.DestinationEarnings(7) == 2)
clock = clock + 6 * 86400
assert(#dr.DestinationEarnings(7) == 0 and #dr.DestinationEarnings(30) == 2)
dr.ResetEarnings()
assert(#dr.DestinationEarnings(30) == 0 and #log.rides > 0, "reset keeps legacy history")
advance(1)
assert(dr.DestinationEarnings(1)[1].rate == 0, "open but idle")
clock = clock + 121 * 86400
dr.LogPrune()
assert(next(log.destinations) == nil, "old buckets pruned")
-- the driver typed "Org": the minutes go under the station's own name, as the payment does
dr.Stations = function() return { { place = "Orgrimmar", open = true }, { place = "Ratchet", open = false } } end
places, customer = { "Org" }, { station = "Orgrimmar", forPlace = "Org", price = 50000 }
advance(60)
pay(50000)
rows = dr.DestinationEarnings(1)
assert(#rows == 1 and rows[1].name == "Orgrimmar" and rows[1].open == 60 and rows[1].rate == 50000, "a typed name is not a second place")

-- away from any station a listed place still has one name, however it was typed
W.ExactPlace = function(name) if name == "Org" or name == "Orgrimmar" then return { name = "Orgrimmar" } end end
dr.Stations = function() return {} end
customer = { forPlace = "Org", price = 50000 }
advance(60)
pay(50000)
rows = dr.DestinationEarnings(1)
assert(#rows == 1 and rows[1].open == 120 and rows[1].copper == 100000, "a typed alias is the listed place")

-- a rider who left the list a moment ago and pays now: the payment brings their row along
local gone = { station = "Orgrimmar", price = 50000, paid = 50000 }
customer = nil
W.Fire("DRIVE_PAID", "Rider", 50000, 0, "driver", true, "t", 50000, gone)
rows = dr.DestinationEarnings(1)
assert(rows[1].copper == 150000 and rows[1].rides == 3, "a departed rider's payment counts")
W.Fire("DRIVE_PAID", "Stranger", 50000, 0, "driver", true, "t")
assert(dr.DestinationEarnings(1)[1].copper == 150000, "a gift from a stranger is no destination's")
print("Destination earnings tests passed")
