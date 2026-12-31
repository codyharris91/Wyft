-- The one-time copy of Wuber progress. usage: lua5.1 tools/test_import.lua
local W, login, popped = {}, nil, nil
W.OnLogin = function(f) login = f end
W.L = setmetatable({}, { __index = function(_, k) return k end })
StaticPopupDialogs = {}
StaticPopup_Show = function(name) popped = name end
assert(loadfile("Core/Import.lua"))("Wyft", W)

local function fresh() return { milestones = {}, totals = { rides = 0 }, rides = {}, flights = {}, favs = {}, drive = { stats = { rides = 0 } } } end
local bad = 0
local function check(name, ok) print((ok and "ok   " or "FAIL ") .. name) if not ok then bad = bad + 1 end end

-- no Wuber: nothing happens
W.db, WuberDB, popped = fresh(), nil, nil
login()
check("without Wuber nothing is imported", not W.db.importedWuber)

W.db = fresh()
W.db.milestones.rides5 = 50
W.db.favs["wyft pal"] = true
WuberDB = { milestones = { first = 10, rides5 = 20 }, totals = { rides = 26 }, rides = { "a", "b" }, flights = { "f" },
	favs = { ["old pal"] = true }, tierSeen = 3, drive = { stats = { rides = 4 } } }
login()
check("achievements copied, earliest date kept", W.db.milestones.first == 10 and W.db.milestones.rides5 == 20)
check("ride history copied", W.db.totals.rides == 26 and #W.db.rides == 2 and #W.db.flights == 1)
check("favourites merged", W.db.favs["wyft pal"] and W.db.favs["old pal"])
check("driver stats and level copied", W.db.drive.stats.rides == 4 and W.db.tierSeen == 3)
check("shows no popup", popped == nil)
W.db.totals.rides = 99
login()
check("imports once", W.db.totals.rides == 99)

-- more rides in Wyft than in Wuber: Wyft's history stays
W.db = fresh()
W.db.totals.rides, W.db.rides = 30, { "mine" }
login()
check("never replaces a longer history", W.db.totals.rides == 30 and W.db.rides[1] == "mine")

-- what Wuber saves per character, and the Eats tally
W.CHAR_DEFAULTS = { drive = false, price = 5000, service = "", dest = "", destWords = "", caster = "", crew = {}, captain = "",
	paused = false, wizard = false, starter = true, shiftMinutes = 0 }
local function wuber()
	return {
		eats = { got = 2, delivered = 40, verified = 35, stars = 90, rated = 20 },
		chars = {
			mage = { drive = false, price = 5000, eatsCourier = true, eatsFee = 7500, eatsTitle = { n = 35, seen = { bob = 7 } } },
			lock = { drive = true, paused = true, queue = { at = 1 }, shiftEndsAt = 99, price = 12000, dest = "Ratchet", service = "Cabs",
				wizard = true, crew = { { name = "Farra" } }, captain = "", rank = { n = 60, seen = {}, good = { n = 60 } } },
			helper = { crew = { { name = "Boss" } }, captain = "Boss", wizard = true },
		},
	}
end
W.db, WuberDB = fresh(), wuber()
W.db.importedWuber, W.db.totals.rides = true, 7 -- switched on an older Wyft: the first copy is done
login()
local c = W.db.chars or {}
local mage, lock = c.mage or {}, c.lock or {}
check("Eats title, fee and sign-up copied, also after an older import", mage.eatsTitle and mage.eatsTitle.n == 35
	and mage.eatsTitle.seen.bob == 7 and mage.eatsFee == 7500 and mage.eatsCourier == true)
check("Eats tally copied", W.db.eats and W.db.eats.delivered == 40)
check("driver setup and rank copied", lock.price == 12000 and lock.dest == "Ratchet" and lock.service == "Cabs" and lock.wizard == true
	and lock.crew and lock.crew[1].name == "Farra" and lock.rank and lock.rank.n == 60)
check("nobody is put online, paused or given an old queue", not lock.drive and not lock.paused and not lock.queue and not lock.shiftEndsAt)
check("another captain's crew is not copied", c.helper and c.helper.crew == nil and c.helper.captain == nil and c.helper.wizard == nil)
check("the copy is its own", lock.crew and lock.crew ~= WuberDB.chars.lock.crew)
check("the older part is not run again", W.db.totals.rides == 7)
mage.eatsFee, lock.price = 100, 100
login()
check("characters are copied once", mage.eatsFee == 100 and lock.price == 100)

-- what the player already has in Wyft stays
W.db, WuberDB = fresh(), wuber()
W.db.eats = { got = 0, delivered = 50 }
W.db.chars = {
	mage = { eatsFee = 2000, eatsTitle = { n = 36, seen = {} } },
	lock = { price = 5000, dest = "Everlook", service = "", crew = {}, wizard = true, rank = { n = 61, seen = {} } },
}
login()
mage, lock = W.db.chars.mage, W.db.chars.lock
check("a fee set in Wyft and higher counts stay", mage.eatsFee == 2000 and mage.eatsTitle.n == 36 and lock.rank.n == 61 and W.db.eats.delivered == 50)
check("a driver set up in Wyft keeps that setup", lock.price == 5000 and lock.dest == "Everlook" and lock.service == "" and #lock.crew == 0)

-- a Wyft character with only the defaults takes Wuber's setup; a damaged file does no harm
W.db, WuberDB = fresh(), wuber()
W.db.chars = { lock = { price = 5000, dest = "Everlook", crew = {}, wizard = false } }
login()
lock = W.db.chars.lock
check("defaults give way, a set field stays", lock.price == 12000 and lock.dest == "Everlook" and #lock.crew == 1)
W.db, WuberDB = fresh(), { eats = 5, chars = { a = 3, b = { price = "x", eatsFee = {}, eatsTitle = 4, rank = { n = "y" }, crew = 1 }, [4] = {} } }
local fine = pcall(login)
local b = W.db.chars and W.db.chars.b or {}
check("a damaged file does no harm", fine and b.price == nil and b.eatsFee == nil and b.eatsTitle == nil and b.rank == nil and b.crew == nil)
os.exit(bad == 0 and 0 or 1)
