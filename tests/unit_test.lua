-- Unit tests for BiS Path's pure logic. Run: luajit tests/unit_test.lua
local here = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."
local ENV = dofile(here .. "/tests/env.lua")
local BP = ENV.load()

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
local function near(a, b, eps, what)
	assert(math.abs(a - b) <= (eps or 1e-6), string.format("%s: expected %.4f, got %.4f", what or "value", b, a))
end

test("runs for one drop is 1/p", function()
	near(BP.RunsForAll({ 0.1 }), 10, 1e-9, "p=0.1")
	near(BP.RunsForAll({ 1 }), 1, 1e-9, "p=1")
end)

test("runs for two drops is the expected max, not the sum", function()
	-- Two coin flips: E[max of two geometric(1/2)] = 8/3.
	near(BP.RunsForAll({ 0.5, 0.5 }), 8 / 3, 1e-3, "two halves")
	local two = BP.RunsForAll({ 0.12, 0.12 })
	assert(two > 1 / 0.12 and two < 2 / 0.12, "between one drop's runs and the sum")
end)

test("bundled sources share their runs", function()
	local a = { seconds = 2400 / 0.12, bundle = { key = "i:strat", runSec = 2400, p = 0.12, base = 0 } }
	local b = { seconds = 2400 / 0.12, bundle = { key = "i:strat", runSec = 2400, p = 0.12, base = 0 } }
	local q = { seconds = 3600, bundle = { key = "i:strat", runSec = 2400, p = 1, base = 1200 } }
	local alone = a.seconds + b.seconds + q.seconds
	local together = BP.TogetherSeconds({ a, b, q })
	assert(together < alone * 0.8, "bundling saves time")
	near(together, 1200 + 2400 * BP.RunsForAll({ 0.12, 0.12, 1 }), 1e-6, "formula")
	-- Different places do not share.
	local c = { seconds = 100, bundle = { key = "i:scholo", runSec = 2400, p = 1, base = 0 } }
	near(BP.TogetherSeconds({ a, c }), a.seconds + 2400, 1e-6, "two places")
end)

test("effort tiers and text", function()
	assert(BP.EffortTier(30 * 60) == "low")
	assert(BP.EffortTier(3 * 3600) == "medium")
	assert(BP.EffortTier(9 * 3600) == "high")
	assert(BP.EffortText(20 * 60) == "~20 min")
	assert(BP.EffortText(90 * 60) == "~1.5 h")
end)

test("who can wear what", function()
	local cloth = { inv = 1, class = 4, subclass = 1 }
	local leather = { inv = 1, class = 4, subclass = 2 }
	local shield = { inv = 14, class = 4, subclass = 6 }
	local wand = { inv = 26, class = 2, subclass = 19 }
	local libram = { inv = 28, class = 4, subclass = 7 }
	local cloak = { inv = 16, class = 4, subclass = 1 }
	assert(BP.Usable(cloth, "PRIEST", 50) and not BP.Usable(leather, "PRIEST", 50))
	assert(not BP.Usable(shield, "PRIEST", 50) and BP.Usable(shield, "PALADIN", 50))
	assert(BP.Usable(wand, "MAGE", 50) and not BP.Usable(wand, "WARRIOR", 50))
	assert(BP.Usable(libram, "PALADIN", 50) and not BP.Usable(libram, "DRUID", 50))
	assert(BP.Usable(cloak, "WARRIOR", 50), "every class wears cloth cloaks")
	-- Mail from 40: a level 39 hunter wears leather, a level 40 one mail.
	local mail = { inv = 5, class = 4, subclass = 3 }
	assert(not BP.Usable(mail, "HUNTER", 39) and BP.Usable(mail, "HUNTER", 40))
	-- A class mask wins over the type.
	assert(not BP.Usable({ inv = 1, class = 4, subclass = 1, allow = 128 }, "PRIEST", 50), "mage-only")
end)

test("main-hand-only weapons never go in the off hand", function()
	assert(BP.INV_GROUP[21] == "wmh", "main hand only")
	for name, g in pairs(BP.SETUP_GROUPS) do
		for _, grp in ipairs(g.offhand or {}) do assert(grp ~= "wmh", name .. " off hand") end
		local mh = false
		for _, grp in ipairs(g.mainhand or {}) do if grp == "wmh" then mh = true end end
		assert(mh or name == "twohand", name .. " main hand takes them")
	end
end)

test("PvP rank time counts rank points from the current rank", function()
	near(BP.PvPSeconds(13) / 3600, 21750 / BP.RANK_POINTS_PER_HOUR, 1e-3, "rank 13 from none")
	assert(BP.PvPSeconds(0) == 300, "nothing needed: the trip to the vendor")
	local n = BP.PvPNeed(14)
	assert(n and n.points == 24750 and n.week == 10 and n.have == 0, "rank 14: all its points, week 10")
	assert(BP.PvPNeed(0) == nil, "no rank: no need")
end)

test("route merge drops repeated goals", function()
	local steps = {
		{ goals = { { t = "accept", quest = 1 }, { t = "kill", quest = 1, oi = 1 } } },
		{ goals = { { t = "accept", quest = 1 }, { t = "collect", item = 5 } } },
		{ goals = { { t = "goto", map = 1, x = 10, y = 10 } } },
		{ goals = { { t = "goto", map = 1, x = 10, y = 10 } } },
		{ goals = { { t = "turnin", quest = 1 } } },
		{ goals = { { t = "turnin", quest = 1 } } },
	}
	local out, dropped = BP.DedupeSteps(steps)
	assert(#out == 4, "4 steps left, got " .. #out)
	assert(dropped == 4, "4 drops, got " .. tostring(dropped))
	assert(#out[2].goals == 1 and out[2].goals[1].t == "collect", "the second accept is gone")
end)

test("wish lists and blacklist come from FLBiS's saved data", function()
	ForeverLevelingBiSDB.chars.Me.wishLists = { { items = { { id = 77 } } } }
	ForeverLevelingBiSDB.wishLists = { { items = { 88 } } }
	ForeverLevelingBiSDB.chars.Me.blacklist = { item = { [99] = true }, boss = { [5] = true } }
	local w = BP.WishItems()
	assert(w[1005] and w[77] and w[88], "every list, the account's too")
	local bl = BP.Blacklist()
	assert(bl.item[99] and bl.boss[5] and bl.dungeon, "blacklist kinds")
end)

test("the other faction's capitals", function()
	local caps = BP.EnemyCapitals()
	assert(caps[1454] == "Orgrimmar" and not caps[1453], "Alliance: Orgrimmar is hostile, Stormwind is not")
end)

test("event NPCs are recognised by their title", function()
	assert(BP.EventNpc(907), "Darkmoon Faire Exotic Goods")
	assert(not BP.EventNpc(905), "an everyday quartermaster")
end)

test("stages from different picks are ordered by travel, each pick's in order", function()
	local A1 = { goals = { { t = "accept", map = 1, x = 10, y = 10 } } }
	local A2 = { goals = { { t = "turnin", map = 2, x = 50, y = 50 } } }
	local B1 = { goals = { { t = "accept", map = 1, x = 12, y = 10 } } }
	local out = BP.Interleave({ { A1, A2 }, { B1 } })
	assert(out[1] == A1 and out[2] == B1 and out[3] == A2, "A1, then B1 next door, then A2 on another map")
end)

test("a step with no place goes after the placed ones", function()
	local N = { goals = { { t = "accept", quest = 1 } } }        -- no map: no arrow
	local P = { goals = { { t = "accept", map = 1, x = 50, y = 50 } } }
	local out = BP.Interleave({ { N }, { P } })
	assert(out[1] == P and out[2] == N, "the placed step first")
end)

test("your pace: the median of your picks, per kind, once two are timed", function()
	BP.Settings().pace = nil
	near(BP.Pace("quests+group"), 1, 1e-9, "nothing timed")
	assert(not BP.RecordPace("quests+group", 1500, 60), "two minutes or less says nothing")
	BP.RecordPace("quests+group", 1500, 3000)
	near(BP.Pace("quests+group"), 1, 1e-9, "one pick is not enough")
	BP.RecordPace("quests+group", 1500, 2700)
	near(BP.Pace("quests+group"), 1.9, 1e-9, "median of 2.0 and 1.8")
	assert(not BP.RecordPace("quests", 1260, 300), "5 min of a 21 min pick: timed part-way, not counted")
	BP.RecordPace("quests", 1000, 1000)
	near(BP.Pace("dungeons"), 1.8, 1e-9, "another kind: the pace over all kinds once three are timed")
	BP.RecordPace("quests+group", 100, 100000)
	assert(BP.Pace("quests+group") <= 3, "capped")
	BP.Settings().pace = nil
end)

test("a pick's time counts getting there, and says so", function()
	local e = { marginal = 2400, trip = 900, src = { seconds = 1500, groupSeconds = 1800, pace = 1.5, paceN = 3 } }
	assert(BP.PickSeconds(e) == 2400, "with travel")
	local parts = table.concat(BP.TimeParts(e), " | ")
	assert(parts:find("getting there") and parts:find("elites") and parts:find("x1.5"), parts)
	assert(BP.PickSeconds({ src = { seconds = 100 } }) == 100, "no order: the source's time")
end)

test("time on the current pick becomes your pace when the item arrives", function()
	BP.Settings().pace = nil
	local e = { pick = { id = 4242 }, marginal = 1200, src = { kind = "quests", seconds = 900 } }
	for _ = 1, 12 do BP.PaceTick(e, 150) end
	assert(BP.PaceSpent(4242) == 1800)
	local spent, est, partial = BP.PaceDone(4242)
	assert(spent == 1800 and est == 1200 and not partial, "spent against the estimate with travel")
	assert(BP.PaceSpent(4242) == 0, "cleared")
	BP.RecordPace("quests", 1000, 2000)
	near(BP.Pace("quests"), 1.75, 1e-9, "1.5 and 2.0")
	-- A pick already under way when its timing started is not counted.
	local C = Polestar.Compat
	local was = C.IsOnQuest
	C.IsOnQuest = function() return true end
	local q = { pick = { id = 4243 }, marginal = 1200, src = { kind = "quests", seconds = 900, row = { type = "quest", src = { quest = 501 } } } }
	BP.PaceTick(q, 3000)
	local _, _, part = BP.PaceDone(4243)
	C.IsOnQuest = was
	assert(part, "under way: partial")
	near(BP.Pace("quests"), 1.75, 1e-9, "unchanged")
	-- Old partial readings already saved are ignored.
	BP.Settings().pace.kinds.quests.ratios[3] = 0.25
	near(BP.Pace("quests"), 1.75, 1e-9, "a 0.25 reading is ignored")
	BP.Settings().pace = nil
end)

test("an effort level sets the order and the least upgrade", function()
	local s = BP.Settings()
	BP.ApplyEffort("low")
	assert(s.effort == "low" and s.order == "fastest" and s.minUpgrade == 10, "low: quick wins of 10% or more")
	s.minUpgrade = 20 -- changed by hand: holds
	assert(s.minUpgrade == 20)
	BP.ApplyEffort("medium")
	assert(s.order == "value" and s.minUpgrade == 5, "medium: best value, 5%")
	BP.ApplyEffort("high")
	assert(s.order == "impact" and s.minUpgrade == 0, "high: biggest gain, any upgrade")
	BP.ApplyEffort("medium")
	s.order, s.minUpgrade = "value", 0
end)

print(string.format("unit tests: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
