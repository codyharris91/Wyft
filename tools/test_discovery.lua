-- Run from the repository root with lua5.1 tools/test_discovery.lua.
-- Exercise real listing, timers and rate limits without loading WoW or sending chat.
local beacons = assert(loadfile("Net/Beacons.lua"))
local discovery = assert(loadfile("Net/Discovery.lua"))
local function noop() end

local function scene(mark, noFav)
	local now, room, tick = 1000, true, nil
	local sent = {}
	local fb = {
		unreached = {}, saidOther = {}, lastBeacon = {}, bounceAt = {}, whispered = {},
		reachPingAt = {}, qAt = {}, qAddr = {}, reachSent = {}, toldSent = {}, qSent = {},
	}
	local function marked(k) return k == mark end
	local base = { fb = fb, NETK = { DRIVER_TTL = 120 }, now = function() return now end }
	local mods = {
		["Net.Base"] = base, ["Net.Community"] = { CX = {} }, ["Net.Favourites"] = {},
		["Net.Transport"] = { kRoom = function() return room end },
		-- Simulate legacy status hooks even though Wyft no longer supplies them.
		["Net.Vig"] = { saved = marked, savedRoom = marked, savedAsked = noop },
	}
	local W = {
		db = {}, drivers = {}, net = {}, myKey = "test rider",
		On = noop, OnLogin = noop, Listen = noop, Key = string.lower,
		Module = function(name) mods[name] = {} return mods[name] end,
		Mod = function(name) return assert(mods[name], name) end,
		Ruleset = function() return "EU-PvE" end,
		IsVig = marked, IsCreator = marked,
		IsFav = function(k) return not noFav and k == "oak" end,
		After = function(_, callback) tick = callback end,
		SendTo = function(addr, kind)
			assert(kind == "Q", "unexpected message")
			sent[#sent + 1] = addr
			return true
		end,
	}
	beacons("Wyft", W)
	discovery("Wyft", W)
	W.DriversChanged = noop
	local B = W.Mod("Net.Beacons")
	local function add(key, direct)
		B.list(key, { key = key, addr = key, told = not direct, via = "CHANNEL" }, "peer", noop)
	end
	-- Hold transport until both drivers are due, then run the scheduled retry.
	local function retry()
		now = now + 1
		assert(tick, "missing discovery retry")()
	end
	local function pair(direct)
		room = false
		add("anita lift", direct)
		add("oak", direct)
		room = true
		retry()
	end
	local function expect(label, want)
		local got = table.concat(sent, ",")
		assert(got == want, label .. ": expected [" .. want .. "], got [" .. got .. "]")
		print("ok   " .. label)
	end
	return { add = add, pair = pair, expect = expect, fb = fb, limits = base.NETK, retry = retry, sent = sent }
end

local baseline = {}
for _, mark in ipairs({ false, "anita lift", "oak" }) do
	local tag = " (mark: " .. tostring(mark) .. ")"
	local s = scene(mark)
	s.pair(false)
	s.expect("secondhand favourite first" .. tag, "oak,anita lift")
	assert(#s.fb.toldSent == 2, "both requests must use the shared budget")

	s = scene(mark)
	local pending = {}
	for i = 1, s.limits.REACH_QUEUE - 1 do
		pending[i] = "queued" .. i
		s.add(pending[i])
	end
	s.pair(false)
	pending[#pending + 1] = "oak"
	s.expect("last slot goes to favourite, no overflow" .. tag, table.concat(pending, ","))

	s = scene(mark)
	-- Outside the opening burst. The oldest request expires at the next tick.
	for i = 1, s.limits.REACH_TOLD do s.fb.toldSent[i] = 1000 end
	s.fb.toldSent[1] = 1000 - 69
	s.add("anita lift")
	s.add("oak")
	s.expect("no extra requests at 69 seconds" .. tag, "")
	s.retry()
	s.expect("one shared slot at 70 seconds" .. tag, "oak")

	s = scene(mark)
	s.pair(true)
	s.expect("direct favourite first" .. tag, "oak,anita lift")

	-- Compare identical scenes, without assuming which tied driver comes first.
	for _, direct in ipairs({ false, true }) do
		s = scene(mark, true)
		s.pair(direct)
		assert(#s.sent == 2 and s.sent[1] ~= s.sent[2], "expected two distinct drivers")
		if not mark then baseline[direct] = table.concat(s.sent, ",") end
		s.expect((direct and "direct" or "secondhand") .. " without favourites" .. tag, baseline[direct])
	end
end
