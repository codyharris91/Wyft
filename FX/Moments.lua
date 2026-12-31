-- Module: FX.Moments
-- Purpose: when effects play: the ride's screen moments, paid/rating bursts, combat and loading stops, the
--   W.SendStage hook.
-- API: FX.OnRide, FX.OnPaid, FX.OnDrivePaid, FX.FareRun, FX.OnRating, FX.OnDriveRitual (gold portal on a founder's or VIG's own cast), FX.OnVig,
--   FX.OnGoalCheck, FX.PlayThanks, FX.RiderGold (2.6.5: Tonight's goal, the thanks after a ride),
-- Internals: Mod.markRestored (called by Net.Inbox before the ride is restored); Mod.bookingTaken, Mod.thanksWatch,
--   Mod.thanksTry, Mod.thanksStop, Mod.ThanksRun, Mod.THANKS_HOLD (2.6.5); Mod.StopVig
-- Uses: (none)
-- Later: (none)
-- Events: listens Listen RIDE, Listen DRIVE_RITUAL, Listen RATING, Listen PAID, Listen DRIVE_PAID, Listen SETTINGS, On
--   PLAYER_LEAVING_WORLD, On PLAYER_ENTERING_WORLD, On PLAYER_REGEN_DISABLED, On GROUP_ROSTER_UPDATE, On
--   PLAYER_REGEN_ENABLED, login; fires (none); wraps
--   W.SendStage at load (hookSendStage, allow-listed)
-- Standalone: no
-- Test: tests/fx/moments_test.lua
-- From: FX.lua 1079-1217 (Wuber 2.2.1)
--
local _, W = ...
local Mod = W.Module("FX.Moments", {})

local FX = W.FX

local function clock() return W.Num(GetTime()) or 0 end

---------------------------------------------------------------------------
-- The ride's screen moments (rider) and the driver's bursts
---------------------------------------------------------------------------

local seen = {}         -- [rideId .. ":" .. state] = true: each moment once
local loading = false   -- between PLAYER_LEAVING_WORLD and PLAYER_ENTERING_WORLD
local pendingArrival = nil
local portalHandle = nil
local AFTER_ARRIVED = { arrived = true, paying = true, done = true }
local beamOnPortal -- (2.6.5) beamed up: set below

-- founder's or VIG's gold summon (Net.Portal decides; any doubt or a missing check: violet)
local function isGold(r, what)
	local f = W.GoldSummon or W.FounderSummon
	if type(f) ~= "function" then return false end
	local ok, res = pcall(f, r, what)
	return ok and res == true
end

local pendingGold = false
local driverGold = {} -- [rideId] = true: the arrival's summoner was a founder or VIG (kept for the thanks, after the group)

-- (2.6.5) the rider's own moments (arrival, thanks, ride milestones) are gold too when the rider is a VIG or a founder
function FX.RiderGold()
	local me = W.myKey or (type(W.Me) == "function" and W.Me()) or nil
	if me == nil then return false end
	for _, f in ipairs({ "IsCreator" }) do
		if type(W[f]) == "function" then
			local ok, res = pcall(W[f], me)
			if ok and res == true then return true end
		end
	end
	return false
end

local function playArrival()
	pendingArrival = nil
	if portalHandle then
		pcall(portalHandle.Stop, portalHandle, true)
		portalHandle = nil
	end
	-- the name stays "arrival" (gold is an option) so FX.Fullscreen hooks see the moment by its name
	FX.Fullscreen("arrival", pendingGold and { gold = true } or nil)
	pendingGold = false
end

local function scheduleArrival(gold)
	pendingArrival = true
	pendingGold = gold == true
	if loading then return end -- PLAYER_ENTERING_WORLD plays it
	W.After(0.05, function()
		if pendingArrival and not loading then playArrival() end
	end)
end

function FX.OnRide(r)
	if type(r) ~= "table" then
		if portalHandle then
			pcall(portalHandle.Stop, portalHandle)
			portalHandle = nil
		end
		return
	end
	local id = tostring(W.Plain(r.id) or "?")
	local state = W.Str(r.state)
	if not state then return end
	local booked = Mod.bookingTaken()
	if state == "accepted" or booked then
		-- (2.6.5) a driver found (the ride accepted), or the booking taken (W.Booking): once per ride, never both
		local key = id .. ":accepted"
		if not seen[key] then
			seen[key] = true
			FX.Fullscreen(booked and "booking" or "found")
		end
	end
	if state == "done" then Mod.thanksWatch(r) end
	if state == "portal" then
		local key = id .. ":portal"
		if not seen[key] then
			seen[key] = true
			portalHandle = FX.Fullscreen("portal_open", { loop = true, hold = 3, gold = isGold(r) or nil })
		end
		beamOnPortal(r, id) -- (2.6.5) beamed up
	elseif AFTER_ARRIVED[state] then
		if portalHandle then
			pcall(portalHandle.Stop, portalHandle)
			portalHandle = nil
		end
		local key = id .. ":arrived"
		if not seen[key] then
			seen[key] = true
			local byDriver = isGold(r, "arrival") -- the arrival also needs the game's own summoner
			driverGold[id] = byDriver or nil
			scheduleArrival(byDriver or FX.RiderGold())
		end
	elseif portalHandle then
		-- the summon expired or the ride ended: let the portal fade away
		pcall(portalHandle.Stop, portalHandle)
		portalHandle = nil
	end
end

-- The founder's or VIG's own cast: when the cast watcher says they are casting for a rider
-- (DRIVE_RITUAL phase "c", caster = me) the gold portal opens on their own screen too. data.caster, when
-- given, must be me (a key, or "me"/true); a missing caster means the watcher's own cast. Net.Portal
-- decides (W.GoldSummon{own}; any doubt: nothing).
-- Once per ride (data.ride, else the rider's name).
local castSeen = {}
function FX.OnDriveRitual(name, phase, data)
	if phase ~= "c" then return nil end
	local f = W.GoldSummon or W.FounderSummon
	if type(f) ~= "function" then return nil end
	local who = type(data) == "table" and data.caster or nil
	if who == true or who == "me" then who = nil end
	local okF, gold = pcall(f, { own = true, caster = who ~= nil and W.Plain(who) or nil })
	if not okF or gold ~= true then return nil end
	local ride = type(data) == "table" and W.Plain(data.ride) or nil
	local key = tostring(ride or W.Plain(name) or "?")
	if castSeen[key] then return nil end
	castSeen[key] = true
	-- ownRandom: 2.2.3 played nothing here, so this must not shift the shared random numbers
	return FX.Fullscreen("portal_open", { loop = false, gold = true, ownRandom = true })
end

local paidSeen = {}
-- the same buyer (short name, any case) paid just now: one payment is never two bursts
local function shortWho(n)
	n = W.Plain(n)
	if type(n) ~= "string" or n == "" then return nil end
	return W.Key(n)
end
-- Two spellings of one rider: equal keys, or a bare first name ("Ed", from a stage hook) against
-- the same first name carrying a realm or surname tail ("Ed-Realm" reads as "ed realm").
local function samePayer(who)
	local was = FX.paidWho
	if was == nil or who == nil or was == who then return true end
	if not was:find(" ", 1, true) then return was == who:match("^(%S+)") end
	if not who:find(" ", 1, true) then return who == was:match("^(%S+)") end
	return false
end
function FX.OnPaid(id, buyer)
	local key = tostring(W.Plain(id) or "?")
	if paidSeen[key] then return end
	paidSeen[key] = true
	local t = clock()
	local who = shortWho(buyer)
	if FX.paidAt and t - FX.paidAt < 5 and samePayer(who) then return end -- DRIVE_PAID just burst for it
	FX.paidAt, FX.paidWho = t, who
	FX.Fullscreen("paid")
end

local FARE_LADDER = { "fare1", "fare2", "fare3", "fare4", "fare5", "fare6" } -- (the next two are the ready check and the raid warning: false alarms in a trade)
local FARE_RUN_GAP = 600 -- 10 minutes between fares ends the run

local function driverSoundOn()
	local db = W.db
	if not (db and db.sound ~= false) then return false end
	return db.driverSounds ~= "off"
end

function FX.FareRun()
	local n = FX.fareRun or 0
	if n < 2 or not FX.fareRunAt then return 0 end
	local t = clock()
	if t - FX.fareRunAt >= FARE_RUN_GAP then return 0 end
	return n
end

-- DRIVE_PAID (review #20): a trade this window took (Trade-chat and whisper buyers, and crew
-- cashier windows, never reach W.SendStage) gets the coin burst too; a generous tip gets the
-- bigger shower. Once per payment, never twice with the SendStage burst (5 s apart).
-- name, copper, tip, cashierKey, mine, how ("t" traded | "m" marked by hand)
function FX.OnDrivePaid(name, copper, tip, cashierKey, mine, how)
	copper, tip = W.Num(copper) or 0, W.Num(tip) or 0
	if not mine or how ~= "t" or copper <= 0 then return nil end
	local t = clock()
	local who = shortWho(name)
	if FX.paidAt and t - FX.paidAt < 5 and samePayer(who) then return nil end -- (another rider's payment still bursts)
	FX.paidAt, FX.paidWho = t, who
	local which = tip > 0 and "coins" or "paid"
	FX.lastDrivePaid = which
	if not (W.db and W.db.driverSounds == "off") then
		FX.Fullscreen(which)
	end
	if FX.fareRunAt and t - FX.fareRunAt < FARE_RUN_GAP then
		FX.fareRun = (FX.fareRun or 0) + 1
	else
		FX.fareRun = 1
	end
	FX.fareRunAt = t
	if driverSoundOn() then
		W.Sound(tip > 0 and "tip" or "coin")
		W.Sound(FARE_LADDER[math.min(FX.fareRun, #FARE_LADDER)])
	end
	return which
end

-- (2.6.5) five stars: the five-star moment (the big-fare art stays the tip's)
function FX.OnRating(id, name, stars)
	if W.Num(stars) == 5 then FX.Fullscreen("fivestar") end
end

-- (2.6.5) W.Booking turned "accepted" since the last RIDE: the booking was taken (true once per booking)
local bookingWas = nil
function Mod.bookingTaken()
	local B = W.Booking
	if type(B) ~= "table" or type(B.State) ~= "function" then return false end
	local ok, st = pcall(B.State)
	local status = ok and type(st) == "table" and st.status or nil
	local taken = status == "accepted" and bookingWas ~= "accepted"
	bookingWas = status
	return taken
end

-- (2.6.5) Tonight's goal reached: the payment that carried the night's earnings over the goal (W.Driver.ShiftGoalState,
-- read once the shift summary has the payment), once a goal a day.
local goalSeen = {}
function FX.OnGoalCheck(copper)
	local D = W.Driver
	if type(D) ~= "table" or type(D.ShiftGoalState) ~= "function" then return nil end
	local ok, st = pcall(D.ShiftGoalState)
	if not ok or type(st) ~= "table" or st.reached ~= true then return nil end
	local earned, goal = W.Num(st.earned) or 0, W.Num(st.goal) or 0
	if goal <= 0 or earned - (W.Num(copper) or 0) >= goal then return nil end -- reached before this payment
	local day = date and date("%Y-%m-%d") or "?"
	local key = day .. ":" .. goal
	if goalSeen[key] then return nil end
	goalSeen[key] = true
	return FX.Fullscreen("goal")
end
local function goalAfterPaid(name, copper, tip, cashierKey, mine, how)
	if not mine or (W.Num(copper) or 0) <= 0 then return end
	local total = (W.Num(copper) or 0)
	W.After(0.6, function()
		local okG, err = pcall(FX.OnGoalCheck, total)
		if not okG then W.Error("fx goal", err) end
	end)
end

---------------------------------------------------------------------------
-- (2.6.5) Thanks for riding: on the RIDER's screen once the ride is over and they have left the driver's group (a
-- free coupon ride: the smaller version). The closing portal (one of the moment's variations), "Thanks for riding
-- with Wuber" and the driver's name, for a few seconds, before the ride's own rating card. Once per ride, never in
-- combat (waits for it to end, a minute at most), click-through; Reduce motion (or Light) shows the still frame;
-- effects off shows nothing.
---------------------------------------------------------------------------

local THANKS_HOLD = 2.6       -- seconds on screen
local THANKS_WAIT = 600       -- the rider may stay grouped this long after the ride; then no thanks
local thanksSeen, thanksPending = {}, nil
local thanksCard, thanksRun = nil, nil
Mod.THANKS_HOLD = THANKS_HOLD

local function thanksStop()
	thanksRun = nil
	if thanksCard then
		thanksCard:SetScript("OnUpdate", nil)
		thanksCard:Hide()
	end
end
Mod.thanksStop = thanksStop

local function buildThanks()
	local card = CreateFrame("Frame", nil, UIParent)
	pcall(card.SetFrameStrata, card, "LOW")
	pcall(card.SetFrameLevel, card, 4)
	pcall(card.EnableMouse, card, false)
	card:SetSize(400, 400)
	card:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	card:Hide()
	local art = card:CreateTexture(nil, "ARTWORK")
	art:SetPoint("CENTER", card, "CENTER", 0, 0)
	card.art = art
	local T = W.Theme
	local title, who
	if T and type(T.Para) == "function" and type(T.Text) == "function" then
		title = T.Para(card, "title", "white", 360, "bold") -- wraps: a long language's thanks takes two lines
		pcall(title.SetJustifyH, title, "CENTER")
		who = T.Text(card, "heading", "muted", "CENTER", "medium")
	else
		title = card:CreateFontString(nil, "OVERLAY")
		title.SetPara = title.SetText
		who = card:CreateFontString(nil, "OVERLAY")
	end
	title:SetPoint("TOP", art, "BOTTOM", 0, 6)
	who:SetPoint("TOP", title, "BOTTOM", 0, -4)
	card.title, card.who = title, who
	return card
end

local function thanksArt(card, book, frame, gold)
	local info = FX.BookInfo(book)
	local sheet = info and FX.SheetInfo(info.sheet)
	if not sheet then return end
	local ok = pcall(card.art.SetTexture, card.art, "Interface\\AddOns\\Wyft\\Media\\fx\\" .. sheet.file)
	if ok then pcall(card.art.SetBlendMode, card.art, "ADD") end
	card.art:SetTexCoord(FX.FrameCoords(info.sheet, info.first + frame))
	local c = gold and FX.AD_GOLD or info.tint or FX.AD_VIOLET
	card.art:SetVertexColor(c[1], c[2], c[3], 1)
end

-- Plays it now (the checks are the caller's). forced: a variation number (tests, previews); byDriver: the summoner was
-- a founder or VIG. Returns the run or nil.
function FX.PlayThanks(r, forced, byDriver)
	if type(r) ~= "table" then return nil end
	local fxSetting = W.db and W.db.fx
	if fxSetting == "off" then return nil end
	local still = FX.Mode() ~= "full" -- Reduce motion reads "off"; Light: no moving screen moments
	local coupon = (W.Num(r.price) or 0) <= 0
	local slot = coupon and "thanks_coupon" or "thanks"
	local n = FX.Variant(slot, forced)
	local book = FX.ResolveBook(slot, n)
	local info = FX.BookInfo(book)
	if not info then return nil end
	thanksCard = thanksCard or buildThanks()
	local card = thanksCard
	local h = W.Num(UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
	if h <= 0 then h = 768 end
	local gold = byDriver == true or FX.RiderGold()
	local size = math.floor(math.min(h * 0.42, 340) * (coupon and 0.72 or 1) + 0.5)
	card.art:SetSize(size, size)
	card.title:SetPara(W.L["Thanks for riding with Wyft"])
	local name = W.Plain(r.driver)
	name = type(name) == "string" and W.ShowName(name, "driver") or ""
	card.who:SetText(name)
	local run = { start = clock(), book = book, info = info, still = still, coupon = coupon, variant = n, gold = gold }
	thanksRun = run
	thanksArt(card, book, still and (info.still or 0) or 0, gold)
	card:SetAlpha(still and 1 or 0)
	card:Show()
	card:SetScript("OnUpdate", function()
		if thanksRun ~= run then return end
		local t = clock() - run.start
		if t >= THANKS_HOLD then thanksStop() return end
		if run.still then return end
		local fr = math.min(info.count - 1, math.floor(t * info.fps))
		if fr ~= run.frame then
			run.frame = fr
			thanksArt(card, book, fr, gold)
		end
		local a = math.min(1, t / 0.15, (THANKS_HOLD - t) / 0.4)
		card:SetAlpha(math.max(0, a))
	end)
	return run
end
function Mod.ThanksRun() return thanksRun end

local function thanksTry()
	local p = thanksPending
	if not p then return end
	local r = p.ride
	local t = clock()
	if t - p.at > THANKS_WAIT or loading then
		if t - p.at > THANKS_WAIT then thanksPending = nil end
		return
	end
	if r.driverKey and type(W.InGroupWith) == "function" and W.InGroupWith(r.driverKey) then return end -- still with the driver
	if p.combatAt and t - p.combatAt > 60 then thanksPending = nil return end
	if W.InCombat() then
		p.combatAt = p.combatAt or t
		return -- PLAYER_REGEN_ENABLED tries again
	end
	thanksPending = nil
	local ok, err = pcall(FX.PlayThanks, r, nil, p.gold)
	if not ok then W.Error("fx thanks", err) end
end
Mod.thanksTry = thanksTry

-- A ride that reached "done" after arriving (not removed, never a ride that failed): watched until the rider is out of
-- the driver's group.
function Mod.thanksWatch(r)
	if type(r) ~= "table" or r ~= W.ride then return end
	local id = tostring(W.Plain(r.id) or "?")
	if thanksSeen[id] then return end
	if not W.Num(r.arrivedAt) or r.removed or r.unpaid then return end
	thanksSeen[id] = true
	thanksPending = { ride = r, at = clock(), gold = driverGold[id] or isGold(r, "arrival") }
	thanksTry()
end

---------------------------------------------------------------------------
-- (2.6.5, moment 12) Beamed up: as the summon arrives (the ride's "portal" stage, the moment FX.OnRide opens the
-- portal), a column of light comes down onto the RIDER's own character and lifts them. An addon cannot anchor to the
-- player's model, so it is a short screen moment: the beam centred across the screen, its top on the screen's top,
-- BEAM_H of the screen high, which puts the art's foot (FX.BEAM_FOOT = 87.9% down the frame) at 57% of the screen
-- from the top: where the game's default camera stands the player's feet (the character is drawn just below the
-- middle of the screen). A tall narrow column still reads right when the camera is zoomed or tilted: it always
-- passes through the middle of the screen where the character is. Once per ride, never in combat (combat stops it
-- at once), not during a cinematic or a loading screen; Reduce motion (or Light) shows the brightest frame still;
-- effects off shows nothing. Gold when the rider is a founder or a VIG, or the summon is a gold one (W.GoldSummon).
-- Its own card (like the thanks), so the portal under it keeps playing.
---------------------------------------------------------------------------

local BEAM_H = 0.652          -- of the screen's height
local beam = { card = nil, run = nil, seen = {} }
Mod.BEAM_H = BEAM_H

local function beamStop()
	beam.run = nil
	if beam.card then
		beam.card:SetScript("OnUpdate", nil)
		beam.card:Hide()
	end
end
Mod.beamStop = beamStop

-- the rider's own look, or the summon's (any doubt: violet)
local function beamGold(r)
	return FX.RiderGold() or isGold(r)
end
Mod.beamGold = beamGold

local function beamFrame(art, info, frame)
	art:SetTexCoord(FX.FrameCoords(info.sheet, info.first + frame))
end

-- Plays it now (the caller checked once-per-ride). Returns the run or nil.
function FX.PlayBeam(r, opts)
	if type(r) ~= "table" then return nil end
	if W.db and W.db.fx == "off" then return nil end
	if W.InCombat() or loading or (FX.CinematicPlaying and FX.CinematicPlaying()) then return nil end
	local info = FX.BookInfo("beam")
	local sheet = info and FX.SheetInfo(info.sheet)
	if not sheet then return nil end
	local still = FX.Mode() ~= "full" -- Reduce motion reads "off"; Light: no moving screen moments
	if not beam.card then
		local card = CreateFrame("Frame", nil, UIParent)
		pcall(card.SetFrameStrata, card, "LOW")
		pcall(card.SetFrameLevel, card, 3) -- over the portal (level 1), under the thanks card
		pcall(card.EnableMouse, card, false)
		card:Hide()
		card.art = card:CreateTexture(nil, "ARTWORK")
		card.art:SetAllPoints(card)
		beam.card = card
	end
	local card = beam.card
	local h = W.Num(UIParent and UIParent.GetHeight and UIParent:GetHeight()) or 768
	if h <= 0 then h = 768 end
	local bh = math.floor(h * BEAM_H + 0.5)
	card:ClearAllPoints()
	card:SetPoint("TOP", UIParent, "TOP", 0, 0)
	card:SetSize(math.floor(bh / 2 + 0.5), bh)
	local okT = pcall(card.art.SetTexture, card.art, "Interface\\AddOns\\Wyft\\Media\\fx\\" .. sheet.file)
	if okT then pcall(card.art.SetBlendMode, card.art, "ADD") end
	local gold
	if type(opts) == "table" and opts.gold ~= nil then gold = opts.gold == true else gold = beamGold(r) end -- (the preview forces it)
	local c = gold and { 0.976, 0.773, 0.243 } or info.tint or FX.AD_VIOLET
	card.art:SetVertexColor(c[1], c[2], c[3], 1)
	local dur = info.count / info.fps
	local run = { start = clock(), still = still, gold = gold, dur = dur, info = info, card = card }
	beam.run = run
	beamFrame(card.art, info, still and (info.still or 0) or 0)
	local peak = 0.85
	card:SetAlpha(still and peak or 0)
	card:Show()
	card:SetScript("OnUpdate", function()
		if beam.run ~= run then return end
		local t = clock() - run.start
		if t >= dur then beamStop() return end
		if run.still then return end
		local fr = math.min(info.count - 1, math.floor(t * info.fps))
		if fr ~= run.frame then
			run.frame = fr
			beamFrame(card.art, info, fr)
		end
		card:SetAlpha(peak * math.max(0, math.min(1, t / 0.1, (dur - t) / 0.2)))
	end)
	return run
end
function Mod.BeamRun() return beam.run end

-- the ride's summon arrived: once per ride
beamOnPortal = function(r, id)
	local key = id .. ":beam"
	if beam.seen[key] then return end
	beam.seen[key] = true
	local ok, err = pcall(FX.PlayBeam, r)
	if not ok then W.Error("fx beam", err) end
end

W.Listen("RIDE", function(r) FX.OnRide(r) end)
W.Listen("RATING", function(id, name, stars) FX.OnRating(id, name, stars) end)
W.Listen("PAID", function(id) FX.OnPaid(id) end) -- if NET ever fires it
W.Listen("GIFTED", function(r) FX.OnPaid("gift:" .. tostring(r.id)) end) -- (2.7.0) the approved paid flash
W.Listen("DRIVE_RITUAL", function(...) FX.OnDriveRitual(...) end)
W.Listen("DRIVE_PAID", function(...) FX.OnDrivePaid(...) end)
W.Listen("DRIVE_PAID", goalAfterPaid) -- (2.6.5) Tonight's goal
W.On("GROUP_ROSTER_UPDATE", function() if thanksPending then thanksTry() end end) -- (2.6.5) the rider left the driver's group
W.On("PLAYER_REGEN_ENABLED", function() if thanksPending then W.After(0.5, thanksTry) end end)
-- Effects (fx) or Reduce motion (FX.Mode reads "off" while it is on): every flipbook on screen takes the new mode now
W.Listen("SETTINGS", function(key)
	if key == nil or key == "fx" or key == "reduceMotion" then FX.Refresh() end
end)

W.On("PLAYER_LEAVING_WORLD", function() loading = true end)
W.On("PLAYER_ENTERING_WORLD", function()
	loading = false
	if pendingArrival then
		W.After(0.3, function()
			if pendingArrival and not loading then playArrival() end
		end)
	end
end)
W.On("PLAYER_REGEN_DISABLED", function()
	FX.StopAll(true)
	thanksStop()
	beamStop()
end)

-- The driver's "paid" stage goes out through W.SendStage (Driver.lua and WuberAPI.Status
-- both call it): a small burst on the driver's screen once per ride.
local function hookSendStage()
	local orig = W.SendStage
	if type(orig) ~= "function" or FX.sendStageHooked then return end
	FX.sendStageHooked = true
	W.SendStage = function(id, stage, buyer, ...)
		local a, b, c = orig(id, stage, buyer, ...)
		if stage == "paid" and a then
			local ok, err = pcall(FX.OnPaid, id, buyer)
			if not ok then W.Error("fx paid", err) end
		end
		return a, b, c
	end
end
hookSendStage()

-- a ride restored after /reload must not replay its moments. Net.Inbox calls this just before it restores
-- the ride (its login handler runs before this module's, and the restore fires RIDE at once).
function Mod.markRestored()
	local saved = W.db and W.db.ride
	if type(saved) == "table" and saved.id ~= nil then
		local id = tostring(saved.id)
		if saved.state == "portal" or AFTER_ARRIVED[saved.state] then seen[id .. ":portal"] = true beam.seen[id .. ":beam"] = true end -- (a ride only asked for still plays its portal later)
		if AFTER_ARRIVED[saved.state] then seen[id .. ":arrived"] = true end
		if saved.state ~= "requesting" then seen[id .. ":accepted"] = true end
		if saved.state == "done" then thanksSeen[id] = true end -- (a thanks never comes back with a /reload)
	end
end

W.OnLogin(function()
	hookSendStage()
	Mod.markRestored()
end)
