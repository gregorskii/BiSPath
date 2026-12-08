-- BiS Path: your pace. Polestar's times are formulas; the only real timings are
-- yours. While a pick is the tracker's current one and the tracker is on
-- screen, the time you spend in game (not away) counts toward it. When the
-- item arrives, actual / estimated goes into your pace for that kind of
-- content, and later estimates use it.
local _, ns = ...
local BP = ns.BP

local KEEP = 8          -- ratios kept per kind (the newest)
local MIN_SPENT = 120   -- a pick done in under 2 minutes says nothing about pace
local LO, HI = 0.25, 6  -- one odd pick can't swing it too far
local TICK = 5          -- seconds between counts
local PARTIAL = 1 / 3   -- faster than this, the timing missed part of the pick

local function store()
	local s = BP.Settings()
	s.pace = s.pace or {}
	s.pace.kinds = s.pace.kinds or {}   -- key -> { ratios }
	s.pace.timing = s.pace.timing or {} -- itemId -> { est, spent, key }
	return s.pace
end

-- The kind of content a source is, for pace: a group quest is its own kind.
function BP.PaceKey(src)
	if not src then return nil end
	return (src.kind or "other") .. (src.group and src.kind == "quests" and "+group" or "")
end

local function median(t)
	if #t == 0 then return nil end
	local c = {}
	for i, v in ipairs(t) do c[i] = v end
	table.sort(c)
	local m = math.floor((#c + 1) / 2)
	return (#c % 2 == 1) and c[m] or (c[m] + c[m + 1]) / 2
end

-- How much longer (or shorter) you take than estimated for this kind, and on
-- how many picks that rests. 1 until two picks of the kind are timed; with
-- fewer, your pace over all kinds once three picks are timed.
function BP.Pace(key)
	local p = store()
	local function real(t)
		local out = {}
		for _, r in ipairs(t or {}) do if r >= PARTIAL then out[#out + 1] = r end end
		return out
	end
	local own = real(key and p.kinds[key] and p.kinds[key].ratios)
	if #own >= 2 then
		return math.max(0.5, math.min(3, median(own))), #own
	end
	local all = {}
	for _, k in pairs(p.kinds) do for _, r in ipairs(real(k.ratios)) do all[#all + 1] = r end end
	if #all >= 3 then return math.max(0.5, math.min(3, median(all))), #all end
	return 1, 0
end

-- Record one pick done: spent seconds against the estimate.
function BP.RecordPace(key, est, spent)
	if not key or not est or est <= 0 or spent < MIN_SPENT or spent / est < PARTIAL then return nil end
	local p = store()
	p.kinds[key] = p.kinds[key] or { ratios = {} }
	local r = p.kinds[key].ratios
	r[#r + 1] = math.max(LO, math.min(HI, spent / est))
	while #r > KEEP do table.remove(r, 1) end
	return spent / est
end

function BP.ForgetPace()
	BP.Settings().pace = nil
	BP.Print("Your pace is forgotten: estimates are Polestar's again until you finish a few picks.")
end

-- The time it was estimated at: the pick's whole share with travel, without
-- your pace (that is what is being measured).
local function estimate(e)
	local secs = e.marginal or e.added or (e.src and e.src.seconds) or 0
	local f = e.src and e.src.pace or 1
	return secs / f
end

-- Was the pick under way before its timing started (a quest chain past its
-- first stage, or the quest already in your log)? Then it can't say your pace.
local function underWay(e)
	local row = e.src and e.src.row
	local q = row and row.type == "quest" and row.src and row.src.quest
	if not q then return false end
	local L = Polestar and Polestar.Lookup
	if L and L.ChainProgress then
		local ok, prog = pcall(L.ChainProgress, q)
		if ok and type(prog) == "table" and (prog.step or 1) > 1 then return true end
	end
	local K = Polestar and Polestar.Compat
	if K and K.IsOnQuest then
		local ok, on = pcall(K.IsOnQuest, q)
		if ok and on then return true end
	end
	return false
end

-- Count time on the current pick (called every few seconds).
function BP.PaceTick(e, dt)
	if not (e and e.pick and e.src) then return end
	if UnitIsAFK and BP.Known(UnitIsAFK("player")) then return end
	local t = store().timing
	local rec = t[e.pick.id]
	if not rec then
		rec = { est = estimate(e), spent = 0, key = BP.PaceKey(e.src), partial = underWay(e) or nil }
		t[e.pick.id] = rec
	end
	rec.spent = rec.spent + dt
end

function BP.PaceSpent(id)
	local p = BP.Settings().pace
	local rec = p and p.timing and p.timing[id]
	return rec and rec.spent or 0
end

-- The item arrived: its timing goes into your pace. Returns spent, est.
function BP.PaceDone(id)
	local t = store().timing
	local rec = t[id]
	t[id] = nil
	if not rec then return nil end
	local partial = rec.partial or (rec.est > 0 and rec.spent / rec.est < PARTIAL)
	if not partial then BP.RecordPace(rec.key, rec.est, rec.spent) end
	return rec.spent, rec.est, partial
end

-- The few seconds' clock (a ticker: nothing runs every frame).
local function tick()
	-- Only while the tracker is on screen: hidden, you are doing something else.
	if not (BP.Tracker and BP.Tracker.Active and BP.Tracker.Active()) then return end
	local e = BP.Tracker.Current and BP.Tracker.Current()
	if e then BP.PaceTick(e, TICK) end
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(TICK, tick) end
BP.PaceClock = tick -- for tests
