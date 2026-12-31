-- A one-time copy of the player's Wuber progress: achievements, ride history, favourites, driver stats, and what is saved
-- per character (Eats title and fee, a driver's rank, price and setup).
-- The game only loads Wuber's saved settings while Wuber is enabled, so this runs on the first login with
-- both addons on. It shows nothing and sends nothing; turning Wuber off is up to the player.
local _, W = ...

local function tbl(t) return type(t) == "table" and t or {} end

local function copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = copy(x) end
	return out
end

local function import(db, old)
	db.milestones = tbl(db.milestones)
	for id, at in pairs(tbl(old.milestones)) do
		local mine = db.milestones[id]
		if not mine or (type(at) == "number" and at > 0 and at < mine) then db.milestones[id] = at end
	end
	db.favs = tbl(db.favs)
	for k, v in pairs(tbl(old.favs)) do
		if db.favs[k] == nil then db.favs[k] = copy(v) end
	end
	-- the history moves as one piece, and only over a shorter one
	if (tonumber(tbl(old.totals).rides) or 0) > (tonumber(tbl(db.totals).rides) or 0) then
		for _, k in ipairs({ "totals", "rides", "flights", "flyCal", "flightNodes", "mapCal" }) do
			if old[k] ~= nil then db[k] = copy(old[k]) end
		end
	end
	if (tonumber(tbl(tbl(old.drive).stats).rides) or 0) > (tonumber(tbl(tbl(db.drive).stats).rides) or 0) then
		db.drive = copy(old.drive)
	end
	if (tonumber(old.tierSeen) or 0) > (tonumber(db.tierSeen) or 0) then db.tierSeen = old.tierSeen end
end

-- A character's own data. Only these fields: never what would put somebody online (drive, paused, queue, a running shift).
local EATS_FIELDS = { eatsCourier = "boolean", eatsFee = "number" }
local SETUP_FIELDS = { price = "number", service = "string", dest = "string", destWords = "string", caster = "string",
	starter = "boolean", shiftMinutes = "number", crew = "table", regulars = "table", youDecide = "number", wizard = "boolean" }

local function unset(mine, key)
	local v = mine[key]
	if type(v) == "table" then return next(v) == nil end
	return v == nil or v == tbl(W.CHAR_DEFAULTS)[key]
end

local function take(mine, old, fields)
	for key, kind in pairs(fields) do
		if type(old[key]) == kind and unset(mine, key) then mine[key] = copy(old[key]) end
	end
end

-- a verified count moves as one piece, and only over a lower one
local function takeCount(mine, old, key)
	local n = tbl(old[key]).n
	if type(n) == "number" and n > (tonumber(tbl(mine[key]).n) or 0) then mine[key] = copy(old[key]) end
end

local function importCharacters(db, old)
	local delivered = tonumber(tbl(old.eats).delivered) or 0
	local got = tonumber(tbl(old.eats).got) or 0
	local mine = tbl(db.eats)
	if delivered + got > (tonumber(mine.delivered) or 0) + (tonumber(mine.got) or 0) then db.eats = copy(old.eats) end
	db.chars = tbl(db.chars)
	for key, was in pairs(tbl(old.chars)) do
		if type(key) == "string" and type(was) == "table" then
			local c = db.chars[key]
			if type(c) ~= "table" then c = {} db.chars[key] = c end
			takeCount(c, was, "eatsTitle")
			takeCount(c, was, "rank")
			take(c, was, EATS_FIELDS)
			-- (set up in Wyft already: that setup stays. A helper in somebody else's crew has none of their own)
			if c.wizard ~= true and (was.captain == nil or was.captain == "") then take(c, was, SETUP_FIELDS) end
		end
	end
end

W.OnLogin(function()
	local old, db = _G.WuberDB, W.db
	if type(old) ~= "table" or type(db) ~= "table" then return end
	if not db.importedWuber then
		import(db, old)
		db.importedWuber = true
	end
	-- (new in 1.0.12, with its own mark: players who switched before get this part too)
	if not db.importedWuberChars then
		importCharacters(db, old)
		db.importedWuberChars = true
	end
end)
