-- End-to-end smoke test: optimize, route, checklist, details, with each bug
-- we fixed held as an assertion. Run: luajit tests/smoke_test.lua
local here = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."
local ENV = dofile(here .. "/tests/env.lua")
local BP, frames = ENV.load()
-- A plan run before the window was ever opened (following Forever Leveling
-- BiS's spec at login): it runs without the window's button and bar.
do
	assert(not BiSPathFrame, "no window yet")
	BP.RunOptimize()
	for _ = 1, 10000 do
		local busy = false
		for _, f in ipairs(frames) do
			local u = f._scripts.OnUpdate
			if u then busy = true; u(f, 0.016) end
		end
		if not busy then break end
	end
	assert(BP.LastPlan, "planned without the window")
end
-- The first /bpath opens the window (a new frame starts out shown).
SlashCmdList.BISPATH("")
assert(BiSPathFrame and BiSPathFrame:IsShown(), "the first /bpath opens the window")
SlashCmdList.BISPATH("")
assert(not BiSPathFrame:IsShown(), "the second closes it")

-- Open the window, run Optimize, drive OnUpdate until it finishes.
BP.Toggle()
BP.RunOptimize()
for _ = 1, 10000 do
	local busy = false
	for _, f in ipairs(frames) do
		local u = f._scripts.OnUpdate
		if u then busy = true; u(f, 0.016) end
	end
	if not busy then break end
end
local plan = assert(BP.LastPlan, "no plan")
for _, e in ipairs(plan.slots) do
	if e.pick then
		print(string.format("%-9s item %d  %3d%%  %s  %s  gain=%s why=%s", e.slot.key, e.pick.id, math.floor(e.pct * 100 + 0.5),
			e.src and e.src.kind or "-", e.src and BP.EffortText(e.src.seconds) or "-", tostring(e.gain), tostring(e.why)))
	end
end
print("route:", BP.BuildRoute(plan))
BP.PrintLog()
-- A second run hits the caches.
BP.RunOptimize()
for _ = 1, 10000 do
	local busy = false
	for _, f in ipairs(frames) do
		local u = f._scripts.OnUpdate
		if u then busy = true; u(f, 0.016) end
	end
	if not busy then break end
end
BP.PrintLog()
-- Checklist renders, and says what the plan takes.
SlashCmdList.BISPATH("guide")
local cl = BP.Checklist(BP.LastPlan)
for _, m in ipairs(cl.materials) do print(string.format("material %s x%d have %d left %d way %s cost %s", tostring(m.name), m.count, m.have, m.left, m.way, tostring(m.cost))) end
for _, r in ipairs(cl.reps) do print("rep", r.name, r.standing) end
for k, p in pairs(cl.profs) do print("prof", k, p.level, tostring(p.train)) end
print("money vendor/ah/unpriced", cl.money.vendor, cl.money.ah, cl.money.unpriced)
for _, e in ipairs(plan.slots) do
	assert(not (e.pick and e.pick.id == 1008 and e.pick.src), "Horde vendor item was offered")
	assert(not (e.pick and e.pick.id == 1011), "PvP rank gear from an Orgrimmar vendor was offered")
	assert(not (e.pick and e.pick.id == 1021), "honor gear from a PvP vendor was planned with PvP off")
	assert(not (e.pick and e.pick.id == 1013 and e.pick.src), "a Darkmoon Faire vendor's item was planned")
	assert(not (e.pick and (e.pick.id == 1014 or e.pick.id == 1015 or e.pick.id == 1016)), "a lucky roll (chest or world drop under 1%) was planned")
end
local wrist
for _, e in ipairs(plan.slots) do if e.slot.key == "wrist" then wrist = e end end
assert(wrist and wrist.pick and wrist.pick.id == 1009 and wrist.why == "bundled", "wrist should be bundled with the Strat quest")
print(string.format("bundled: wrist 1009 with %s; plan %s together vs %s one by one", wrist.bundle and wrist.bundle.name or "?", BP.EffortText(plan.seconds), BP.EffortText(plan.alone)))
-- PvP on, any effort: the Alliance item is offered, the Horde one never.
BP.Settings().content.pvp = true
BP.Settings().effort = "high"
BP.RunOptimize()
for _ = 1, 10000 do
	local busy = false
	for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then busy = true; u(f, 0.016) end end
	if not busy then break end
end
local got = {}
for _, e in ipairs(BP.LastPlan.slots) do if e.pick then got[e.pick.id] = e end end
assert(got[1012] and got[1012].src.kind == "pvp", "Alliance PvP item not offered with PvP on")
assert(not got[1011], "Horde PvP item offered")
-- Honor gear (a PvP vendor's, no rank): PvP, never a plain vendor buy.
assert(BP.IsPvpItem(1021) == "honor" and BP.IsPvpItem(1012) == "rank" and BP.IsPvpItem(1008) == false, "PvP item kinds")
-- The Premier staff needs rank 14 too; with PvP on and High effort, its climb
-- is shared with the rank 13 shoulders.
assert(BP.PremierRank(1021) == 14 and BP.PremierRank(1012) == nil, "Premier weapons: rank 14")
local premier = got[1021] or {}
for _, e in ipairs(BP.LastPlan.slots) do
	for _, a in ipairs(e.alts or {}) do if a.id == 1021 then premier = premier.src and premier or { src = a.src } end end
end
print("premier staff", premier.src and premier.src.kind, premier.src and premier.src.rank)
if premier.src then
	assert(premier.src.kind == "pvp" and premier.src.honor and premier.src.rank == 14 and premier.src.rankNeed, "honor staff behind rank 14")
	local text = BP.UIKit.sourceText(premier.src)
	assert(text:find("honor and battleground marks", 1, true) and text:find("rank 14", 1, true) and text:find("week 10", 1, true), "honor gear row text: " .. text)
end
print("pvp: shoulder 1012 offered,", BP.EffortText(got[1012].src.seconds), "rank", got[1012].src.rank)
assert(got[1012].src.rankNeed and got[1012].src.rankNeed.points == 21750, "rank 13 from none: 21,750 rank points")
-- Grinds count once: two picks wanting ranks 13 and 14 climb once, to 14;
-- two wanting the same faction earn it once.
do
	local r13, r14 = BP.PvPNeed(13), BP.PvPNeed(14)
	local a = { seconds = r13.seconds + 300, rankNeed = r13 }
	local b = { seconds = r14.seconds + 300, rankNeed = r14 }
	assert(BP.TogetherSeconds({ a, b }) == r14.seconds + 600, "one climb, to the higher rank")
	local ad = { faction = 529, name = "Argent Dawn", standing = 6, seconds = 20 * 3600 }
	local x = { seconds = 21 * 3600, repNeeds = { ad } }
	local y = { seconds = 22 * 3600, repNeeds = { { faction = 529, name = "Argent Dawn", standing = 5, seconds = 8 * 3600 } } }
	assert(BP.TogetherSeconds({ x, y }) == (1 + 14 + 20) * 3600, "one faction, earned once")
	local z = { seconds = 5 * 3600, repNeeds = { { faction = 609, name = "Cenarion Circle", standing = 6, seconds = 4 * 3600 } } }
	assert(BP.TogetherSeconds({ x, z }) == (21 + 5) * 3600, "different factions both count")
	-- Two picks down one quest chain (Tier 0.5's Sandals, then its Crown):
	-- the steps they share once, each one's own steps and time outside them.
	local sandals = { seconds = 3000, chainSteps = { [1] = 1000, [2] = 1500 } }
	local crown = { seconds = 5000, chainSteps = { [1] = 1000, [2] = 1500, [3] = 2000 } }
	assert(BP.TogetherSeconds({ sandals, crown }) == 500 + 500 + 1000 + 1500 + 2000, "a shared chain's steps once")
	-- Steps that add up to more than the pick's own time are scaled down to it.
	assert(BP.TogetherSeconds({ { seconds = 1000, chainSteps = { [9] = 4000 } } }) == 1000, "never more than the pick's own time")
	-- The strip: the rank as a line of its own, to the highest rank wanted.
	local p = { slots = {
		{ slot = { label = "Shoulder" }, pick = { id = 1012 }, src = { kind = "pvp", rank = 13, rankNeed = r13 } },
		{ slot = { label = "Staff" }, pick = { id = 1021 }, src = { kind = "pvp", rank = 14, honor = true, rankNeed = r14 } },
	} }
	local reps = BP.RepSummary(p)
	assert(#reps == 1 and reps[1].pvp and reps[1].standing == 14 and #reps[1].picks == 2 and reps[1].seconds == r14.seconds, "PvP rank in the strip")
	local frac = BP.PickProgress(p.slots[1])
	assert(frac == 0, "the row's bar: rank points")
end
-- On Medium, rank 13 from unranked is far over the cap.
BP.Settings().effort = "medium"
BP.RunOptimize()
for _ = 1, 10000 do
	local busy = false
	for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then busy = true; u(f, 0.016) end end
	if not busy then break end
end
for _, e in ipairs(BP.LastPlan.slots) do assert(not (e.pick and e.pick.id == 1012 and e.pick.src), "rank 13 offered on Medium") end
-- Both specs, a 2 hour session, and the route built from tonight's picks only.
local S = BP.Settings()
S.minUpgrade = 0 -- the checks below are about other rules: every upgrade counts
S.content.pvp, S.effort, S.specMode, S.session = false, "medium", "both", 2
local function drive()
	BP.RunOptimize()
	for _ = 1, 10000 do
		local busy = false
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then busy = true; u(f, 0.016) end end
		if not busy then break end
	end
end
drive()
local P = BP.LastPlan
assert(#P.lines == 2, "both specs should score two lines")
for _, e in ipairs(P.slots) do
	if e.pick then
		print(string.format("both/2h %-9s item %d  order=%s inSession=%s value=%.1f perHour=%s pct=%s", e.slot.key, e.pick.id, tostring(e.order), tostring(e.inSession), e.value or 0,
			e.perHour and string.format("%.1f", e.perHour) or "-", e.pick.linePct and (math.floor(e.pick.linePct[1]*100) .. "/" .. math.floor(e.pick.linePct[2]*100)) or "-"))
	end
end
assert(P.sessionSeconds <= 2 * 3600, "session over budget")
print("session:", P.sessionCount, "picks", BP.EffortText(P.sessionSeconds))
print("route:", BP.BuildRoute(P), "dropped duplicates:", BP.LastLog.routeDropped)
-- A target below the character's level: scored with that level's weights.
S.session, S.specMode, S.target = nil, "main", 55
drive()
assert(BP.LastPlan and BP.LastPlan.exact == false, "target 55 at level 60 should use level-55 weights")
print("target 55 plan ok, exact =", tostring(BP.LastPlan.exact))
SlashCmdList.BISPATH("guide")
for _, e in ipairs(BP.LastPlan.slots) do if e.pick then BP.ShowDetails(e) end end
-- "Take me there" hands Polestar's arrow a full place (a Lua slip once passed only the map).
local navigated
Polestar.Nav.API.Navigate = function(owner, map, x, y, title) navigated = { owner = owner, map = map, x = x, y = y, title = title } return true end
for _, e in ipairs(BP.LastPlan.slots) do if e.pick and e.src and e.src.row and e.src.row.type == "quest" then BP.ShowDetails(e) break end end
BiSPathDetails.go._scripts.OnClick(BiSPathDetails.go)
assert(navigated and navigated.map and navigated.x and navigated.y, "Take me there passed no coordinates")
print("details ok")
-- The tracker: shown after Optimize, the current pick and what to do now, collapses to a bar.
ENV.drive(BP)
assert(BiSPathTracker and BiSPathTracker:IsShown(), "the tracker shows after Optimize")
BP.Tracker.Refresh()
assert(BP.NowText(BP.LastPlan.slots[1]) ~= nil, "a now line")
BP.Account().tracker.collapsed = true
BP.Tracker.Refresh()
BP.Account().tracker.collapsed = nil
-- A click on a pick in the list opens it in place (an accordion); it does
-- not change the current pick (Guide me does). A second click closes it.
local second
for _, r in ipairs(BiSPathTracker.rows or {}) do if r.entry then second = r break end end
if second then
	local clicked = second.entry.pick.id
	second._scripts.OnClick(second, "LeftButton")
	assert(BP.Account().tracker.open == clicked and BP.Account().tracker.focus == nil, "the clicked pick opens, the current stays")
	second._scripts.OnClick(second, "LeftButton")
	assert(BP.Account().tracker.open == nil, "a second click closes it")
end
SlashCmdList.BISPATH("tracker")
assert(not BiSPathTracker:IsShown(), "/bpath tracker hides it")
SlashCmdList.BISPATH("tracker")
print("tracker ok")
-- The Darkmoon Faire: off, its vendor's item never shows; on, it does, with its
-- gold counted as time at the gold-per-hour setting.
S.target, S.specMode, S.session, S.effort = nil, "main", nil, "high"
S.content.faire = true
local fp = ENV.drive(BP)
local faireItem
for _, e in ipairs(fp.slots) do if e.pick and e.pick.id == 1013 then faireItem = e end end
assert(faireItem and faireItem.src and faireItem.src.kind == "faire", "Faire on: the Faire item is planned")
assert(faireItem.src.gold == 50000, "its price is kept as gold")
assert(faireItem.src.seconds < 3600, "gold is not turned into time")
-- A gold budget smaller than its price leaves it for another day.
S.goldBudget = 1
fp = ENV.drive(BP)
for _, e in ipairs(fp.slots) do
	if e.pick and e.pick.id == 1013 then assert(e.inSession == false and e.overGold, "over a 1g budget") end
end
assert(fp.limited, "a gold budget limits the plan")
-- "None": only sources that cost no gold; the vendor item is not even picked.
S.goldBudget = 0
fp = ENV.drive(BP)
for _, e in ipairs(fp.slots) do assert(not (e.pick and e.pick.id == 1013 and e.pick.src), "no-gold plan picked a vendor item") end
for _, e in ipairs(fp.slots) do
	if e.top and e.top[1] == 1013 then assert(e.bestWhy and e.bestWhy:find("your gold is set to None", 1, true), "the best costs gold: " .. tostring(e.bestWhy)) end
end
assert(fp.noGold, "no-gold plan")
S.goldBudget, S.content.faire = nil, false
print("faire and gold ok")
-- One spec alone: shadow's line scores, gains and labels, not the main spec's.
S.specMode = "line:2"
local sp = ENV.drive(BP)
assert(#sp.lines == 1 and sp.lines[1].spec == "shadow" and sp.lines[1].index == 2, "shadow alone")
for _, e in ipairs(sp.slots) do
	if e.pick and e.gain ~= nil and e.pick.id ~= 1005 then assert(e.gain == 1.5, "shadow's gain, got " .. tostring(e.gain)) end
end
S.specMode = "main"
print("single spec ok")
-- Through a reload: the saved plan comes back as it was.
local before = ENV.drive(BP)
local saved = BP.RestorePlan()
assert(saved and saved.restored and #saved.slots == #before.slots, "the plan is saved and restored")
for i, e in ipairs(before.slots) do
	local r = saved.slots[i]
	assert((e.pick and e.pick.id) == (r.pick and r.pick.id), "same pick in slot " .. e.slot.key)
	assert(r.slot.key == e.slot.key, "same slot")
end
-- A real round trip: the saved plan as plain data, restored twice. Every pick keeps
-- its source (allowed or not), and restoring does not change what is saved.
local disk = BP.DataCopy(BP.Settings().plan)
BP.Settings().plan = BP.DataCopy(disk)
for _ = 1, 2 do
	local r = BP.RestorePlan()
	for i, e in ipairs(before.slots) do
		local rp = r.slots[i].pick
		if e.pick and e.src then assert(rp.anySrc, "a restored pick keeps its source: " .. e.slot.key) end
		if e.pick then assert((rp.src ~= nil) == (e.pick.src ~= nil), "allowed stays allowed: " .. e.slot.key) end
	end
end
for i, d in ipairs(disk.slots) do
	assert((d.pick and d.pick.src ~= nil) == (BP.Settings().plan.slots[i].pick and BP.Settings().plan.slots[i].pick.src ~= nil),
		"restoring leaves the saved plan as it was")
end
-- A run that fails keeps the plan you had.
local had, api, err = BP.LastPlan, ForeverLevelingBiS_API, nil
ForeverLevelingBiS_API = nil
BP.Optimize(function() end, function(_, e) err = e end)
for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
ForeverLevelingBiS_API = api
assert(err and BP.LastPlan == had, "a failed run keeps the plan")
-- The route is saved with its steps, and the planner gives them back.
BP.BuildRoute(before)
assert(BP.Settings().route and #BP.Settings().route.steps > 0, "the route's steps are saved")
print("reload ok")
-- Resets: the window and every setting.
SlashCmdList.BISPATH("reset ui")
BP.Settings().effort = "high"
local before = BP.Settings()
SlashCmdList.BISPATH("reset settings")
assert(BP.Settings().effort == "medium", "settings back to defaults")
assert(BP.Settings() == before, "the same settings table: the window's buttons keep working")
-- Reset everything clears the plan and its route too.
ENV.drive(BP)
BP.BuildRoute(BP.LastPlan)
SlashCmdList.BISPATH("reset all")
assert(BP.LastPlan == nil and BP.Settings().plan == nil and BP.Settings().route == nil, "the plan and route are gone")
print("reset ok")
-- A chain with a 426-item step counts that step: hours, not minutes.
assert(BP.ChainSeconds(503) >= 426 * 60, "the whole chain is timed")
print("chain ok")
-- Reputation: a chain stage that wants a standing counts its climb, and the
-- Desolace clans can't both be planned.
S.effort, S.specMode, S.session, S.goldBudget, S.target, S.minUpgrade = "high", "main", nil, nil, nil, 0
local rp = ENV.drive(BP)
local legs
for _, e in ipairs(rp.slots) do if e.slot.key == "legs" then legs = e end end
assert(legs, "a legs row")
assert(#rp.conflicts == 1 and rp.conflicts[1].war == "centaur", "the clan conflict is found")
local hands
for _, e in ipairs(rp.slots) do if e.slot.key == "feet" then hands = e end end
-- A full tie (same standing, same value): the first side by name, the Gelkis, is kept.
assert(rp.conflicts[1].keep == "gelkis", "kept the Gelkis on a tie")
assert(hands.pick and hands.pick.id == 1018 and hands.src.repNeeds[1].seconds == 4 * 3600, "the Gelkis feet, one standing to climb: four hours")
assert(legs.conflict and not (legs.pick and legs.pick.id == 1017), "the Magram legs were swapped out")
-- The route: the reputation step before the gated stage, and Polestar's own guide for the curated pick.
BP.BuildRoute(rp)
local steps = BP.Settings().route.steps
local repAt, stageAt, curated
for i, st in ipairs(steps) do
	for _, g in ipairs(st.goals or {}) do
		if g.t == "rep" then repAt = repAt or i end
		if g.t == "accept" and (g.quest == 506 or g.quest == 508) then stageAt = stageAt or i end
	end
	if st.title == "Curated step" then curated = true end
end
assert(repAt and (not stageAt or repAt <= stageAt), "the reputation step comes first")
-- Polestar's reputation guide is in the route before it, each step only while below the standing.
local guideStep
for _, st in ipairs(steps) do if st.title == "Pick your clan" then guideStep = st end end
assert(guideStep, "Polestar's reputation guide is embedded")
local last = guideStep.when[#guideStep.when]
assert(last.k == "rep" and last.neg and last.standing == 5, "only while below the standing")
assert(curated, "Polestar's hand-written guide is used")
assert(select(2, BP.RepGuide(93, "Magram Clan Centaur")) == "Gelkis and Magram Centaur Reputation", "the clan's guide is found")
for _, st in ipairs(steps) do assert(st.note and st.note:find("For: ", 1, true), "every step names its item") end
print("reputation ok")
-- Item level: off, the best score; on, within 2% the higher item level.
local function feetPick()
	for _, e in ipairs(ENV.drive(BP).slots) do if e.slot.key == "feet" then return e end end
end
S.preferIlvl = false
assert(feetPick().pick.id == 1018, "stats alone: the higher score")
S.preferIlvl = true
local f = feetPick()
assert(f.pick.id == 1020 and f.why == "ilvl", "within 2%: the higher item level")
S.preferIlvl = false
print("ilvl ok")
-- Every effort side by side: each slot's best at Low, Medium and High, and
-- a slot set to its own effort.
S.effort, S.slotEffort = "high", {}
local ep = ENV.drive(BP)
local lowCap, medCap = BP.EFFORT_HOURS.low * 3600, BP.EFFORT_HOURS.medium * 3600
local withTiers, slow = 0, nil
for _, e in ipairs(ep.slots) do
	if e.tiers then
		withTiers = withTiers + 1
		local lo, me, hi = e.tiers.low, e.tiers.medium, e.tiers.high
		if lo then assert(lo.src.seconds <= lowCap, "Low's option fits Low: " .. e.slot.key) end
		if me then assert(me.src.seconds <= medCap, "Medium's option fits Medium: " .. e.slot.key) end
		-- More effort never picks a worse item.
		if lo and me then assert(me.score >= lo.score, "Medium at least Low: " .. e.slot.key) end
		if me and hi then assert(hi.score >= me.score, "High at least Medium: " .. e.slot.key) end
		if hi and hi.src.seconds > lowCap and e.pick and e.pick.id == hi.id and not e.custom then slow = slow or e end
	end
	assert(e.effort == "high" and not e.custom, "every slot follows the window")
end
assert(withTiers > 0, "slots carry each effort's option")
local tt = BP.TierTotals(ep)
assert(tt.low and tt.medium and tt.high and tt.custom, "totals per effort")
assert(tt.low.seconds <= tt.high.seconds + 1, "Low takes no longer than High")
assert(not ep.slotEffort or next(ep.slotEffort) == nil, "no slot set by hand")
assert(BP.PlanEffortText(ep) == "High effort", "plain effort")
-- The compare strip shows the three efforts, High marked; no Custom yet.
local strip = assert(BP.UI_CompareCards and BP.UI_CompareCards(), "the compare strip")
assert(strip.low:IsShown() and strip.medium:IsShown() and strip.high:IsShown() and not strip.custom:IsShown(), "three efforts, no Custom")
assert(strip.high.title:GetText() == "High" and strip.low.line1:GetText():find("picks", 1, true), "cards say what each takes")
-- One slot at Low: its pick fits Low, the rest stay High, and the plan says so.
assert(slow, "a slot whose High pick takes longer than Low allows")
BP.SetSlotEffort(slow.slot.key, "low")
local cp = ENV.drive(BP)
local mine
for _, e in ipairs(cp.slots) do
	if e.slot.key == slow.slot.key then mine = e
	elseif e.slot.key ~= "finger2" and e.slot.key ~= "trinket2" then assert(e.effort == "high", "the others stay High: " .. e.slot.key) end
end
assert(mine.effort == "low" and mine.custom and cp.slotEffort[slow.slot.key] == "low", "the slot has its own effort")
assert(not mine.pick or not mine.src or BP.PickSeconds(mine) <= lowCap or mine.why == "pinned" or mine.why == "wish", "its pick fits Low")
assert(not (mine.pick and mine.pick.id == slow.pick.id), "a quicker item than High's")
assert(BP.PlanEffortText(cp) == "High effort, 1 slot set by hand", "the plan says so: " .. BP.PlanEffortText(cp))
assert(strip.custom:IsShown() and strip.custom.title:GetText() == "Custom", "Custom shows while a slot is set by hand")
-- The slot's menu lists each effort, its own marked, and the way back.
local items = BP._tierItems(mine)
assert(items[2].text:find("> Low", 1, true) and items[#items].text:find("window's effort", 1, true), "the slot's effort menu")
-- Swapping is instant: the slot shows the chosen effort's item before any re-run,
-- and a swap while a run is going queues one more with the newest choice.
local plan0 = BP.LastPlan
BP._chooseTier(mine, "high")
assert(BP.IsOptimizing(), "a re-run starts")
assert(mine.effort == "high" and mine.pick.id == mine.tiers.high.id and BP.LastPlan == plan0, "shown at once, before the re-run")
BP._chooseTier(mine, "low")
assert(mine.effort == "low" and (not mine.tiers.low or mine.pick.id == mine.tiers.low.id), "and back")
ENV.drive(BP); ENV.drive(BP)
local after
for _, e in ipairs(BP.LastPlan.slots) do if e.slot.key == slow.slot.key then after = e end end
assert(after.effort == "low" and after.custom, "the queued re-run used the last choice")
-- A card swaps every slot at once too, before the re-run.
local before = BP.LastPlan
BP._chooseAll("medium")
assert(BP.LastPlan == before, "no re-run yet")
for _, e in ipairs(before.slots) do
	if e.tiers then
		assert(e.effort == "medium" and not e.custom, "every slot at Medium at once: " .. e.slot.key)
		if e.tiers.medium then assert(e.pick.id == e.tiers.medium.id, "Medium's item: " .. e.slot.key) end
	end
end
ENV.drive(BP)
assert(BP.Settings().effort == "medium" and BP.CustomSlotCount() == 0, "the window's effort and no slots by hand")
BP._chooseAll("high")
ENV.drive(BP)
BP.SetSlotEffort(slow.slot.key, "low")
ENV.drive(BP)
-- Every slot side by side: the cards head the columns, the plan's choice marked.
S.compareView = true
BP.RefreshPlanView()
assert(BP.UI_CompareCards().low:IsShown() and not BP.UI_CompareCards().custom:IsShown(), "columns: Low, Medium, High")
S.compareView = nil
BP.RefreshPlanView()
cp = BP.LastPlan
-- Kept through a reload.
BP.SavePlan(cp)
local back = BP.RestorePlan()
local rmine
for _, e in ipairs(back.slots) do if e.slot.key == slow.slot.key then rmine = e end end
assert(rmine.custom and rmine.effort == "low" and rmine.tiers and rmine.tiers.high and back.slotEffort[slow.slot.key] == "low", "restored with its efforts")
-- The window's effort set to the slot's own: no longer "by hand"; Clear puts every slot back.
BP.SetSlotEffort(slow.slot.key, "high")
assert(BP.CustomSlotCount() == 0, "the window's own effort is no override")
BP.SetSlotEffort(slow.slot.key, "low")
BP.ClearSlotEfforts()
assert(BP.CustomSlotCount() == 0, "cleared")
-- A swap re-run judges nothing again: every source comes from the cache.
ENV.drive(BP)
local lc = BP.LastLog.counts
assert((lc["sources judged (cached)"] or 0) > 0 and not lc["source lookups"], "a re-run is all cached")
print("efforts ok")
-- Basic steps for a quest Polestar builds no guide for, and a one-spawn mob's respawns.
local basic = BP.BasicQuestSteps(503)
assert(basic and #basic >= 1 and basic[1].bpFallback and basic[#basic].goals[1].t == "accept", "basic quest steps")
print("basic ok")
-- Order: fastest puts the quickest pick first; biggest gain the largest.
local function first(p) for _, e in ipairs(p.slots) do if e.order == 1 then return e end end end
S.order = "fastest"
local fp2 = ENV.drive(BP)
local f1 = first(fp2)
-- The first pick is the quickest on its own (later ones may add less: they share runs).
for _, e in ipairs(fp2.slots) do if e.order then assert(e.src.seconds >= f1.src.seconds - 1, "fastest first") end end
S.order = "impact"
local ip = ENV.drive(BP)
local i1 = first(ip)
for _, e in ipairs(ip.slots) do if e.order then assert((e.value or 0) <= (i1.value or 0) + 1e-6, "biggest gain first") end end
S.order = "value"
print("order ok")
-- Times: an ordered pick counts getting there; an open-world elite quest gets time
-- for a group; your pace scales the estimate.
local tp = ENV.drive(BP)
local groupSeen = false
for _, e in ipairs(tp.slots) do
	if e.order then assert(type(e.trip) == "number" and BP.PickSeconds(e) == e.marginal, "with travel: " .. e.slot.key) end
	if e.src and e.src.group and e.src.kind == "quests" then groupSeen = true; assert(e.src.groupSeconds == 1800, "group time") end
end
BP.RecordPace("quests", 1000, 2000); BP.RecordPace("quests", 1000, 2000)
local slow = ENV.drive(BP)
for i, e in ipairs(slow.slots) do
	local was = tp.slots[i]
	if e.src and e.src.kind == "quests" and not e.src.group and was.src and was.src.kind == "quests" and e.pick.id == was.pick.id then
		assert(math.abs(e.src.seconds - was.src.seconds * 2) < 1 and e.src.pace == 2, "your pace doubles a quest's time")
	end
end
BP.Settings().pace = nil
assert(groupSeen, "the elite quest is planned with its group time")
print("times ok")
-- The tracker follows Polestar's step while the BiS Path tab is guiding.
do
	local fp = ENV.drive(BP)
	local list = {}
	for _, e in ipairs(fp.slots) do if e.pick and e.src and not e.have and (not fp.limited or e.inSession) then list[#list + 1] = e end end
	table.sort(list, function(a, b) return (a.order or 999) < (b.order or 999) end)
	assert(#list >= 2, "two picks to follow")
	local last = list[#list]
	local E = Polestar.Engine
	local oldG, oldI = E.GetGuide, E.GetStepIndex
	local idx = 1
	E.GetGuide = function() return { id = "lookup/bispath/1", steps = { { bpFor = last.pick.id }, { note = "For: nothing here" } } } end
	E.GetStepIndex = function() return idx end
	assert(BP.Tracker.Current() == last, "Polestar's step picks the tracker's pick")
	BP.Account().tracker.focus = list[1].pick.id
	assert(BP.Tracker.Current() == list[1], "a pick you click holds while Polestar stays on its step")
	idx = 2
	assert(BP.Tracker.Current() == list[1], "Polestar on a step for no pick: your pick stays")
	E.GetGuide = function() return { id = "levelling/1", steps = {} } end
	assert(BP.Tracker.Current() == list[1], "another tab guiding: Polestar's step says nothing")
	E.GetGuide, E.GetStepIndex = oldG, oldI
	BP.Account().tracker.focus, BP.Account().tracker.psStep = nil, nil
end
print("follow ok")
-- Upgrade at least: the gain as a share of the worn piece; smaller ones stay
-- listed but leave the order, the route and the tracker.
do
	S.minUpgrade = 0
	local any = ENV.drive(BP)
	local pcts = {}
	for _, e in ipairs(any.slots) do
		if e.pick and not e.have and e.gainPct then pcts[#pcts + 1] = e.gainPct end
	end
	assert(#pcts > 0, "gains in percent")
	table.sort(pcts)
	S.minUpgrade = math.floor(pcts[#pcts]) + 1 -- above every pick's gain
	local mp = ENV.drive(BP)
	local smalls = 0
	for _, e in ipairs(mp.slots) do
		if e.small then
			smalls = smalls + 1
			assert(not e.order, "a small upgrade is not ordered")
			assert(e.why == "best" or e.why == "ilvl" or e.why == "bundled", "starred or pinned picks are never small")
		end
	end
	assert(smalls > 0, "picks under the threshold are marked")
	assert(BP.GainText({ gainPct = 23.4 }) == "+23%" and BP.GainText({ newSlot = true }) == "new", "gain text")
	S.minUpgrade = 0
end
print("upgrade threshold ok")
-- In this zone: quests you can take here whose reward is an upgrade, and the
-- quest giver's tooltip line.
do
	local P = Polestar
	C_Map = C_Map or {}
	local oldQ, oldN, oldDB, oldMap, oldPlan = P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit, BP.LastPlan
	local zq = {
		[9001] = { id = 9001, title = "Zone quest", rewards = { 1001 }, start = { npc = { 9101 } } },   -- cloth head: an upgrade
		[9002] = { id = 9002, title = "Elsewhere", rewards = { 1001 }, start = { npc = { 9102 } } },    -- its giver is in another zone
		[9003] = { id = 9003, title = "Leather", choices = { 1003 }, start = { npc = { 9101 } } },      -- not for a priest
	}
	P.Codex.Quest = function(id) return zq[id] or oldQ(id) end
	P.Codex.Npc = function(id)
		if id == 9101 then return { name = "Giver", spawns = { { map = 1434, x = 30, y = 40 } } } end
		if id == 9102 then return { name = "Far", spawns = { { map = 1, x = 1, y = 1 } } } end
		return oldN(id)
	end
	P.QuestDB = { GetAvailableQuests = function() return { 9001, 9002, 9003 } end,
		AvailableFrom = function(n) if n == 9101 then return { 9001, 9003 } end end }
	C_Map.GetBestMapForUnit = function() return 1434 end
	BP.LastPlan = nil
	S.minUpgrade = 0
	BP.Zone.Clear()
	local ups = BP.Zone.Upgrades()
	assert(#ups == 1 and ups[1].quest == 9001 and ups[1].item == 1001 and ups[1].spot.map == 1434, "the zone's one upgrade")
	assert(ups[1].pct and ups[1].slot == "Head", "in percent, with its slot")
	assert(#BP.Zone.GiverLines(9101) == 1, "the giver's tooltip names the upgrade, not the leather")
	S.minUpgrade = 50
	BP.Zone.Clear()
	assert(#BP.Zone.Upgrades() == 0 and #BP.Zone.GiverLines(9101) == 0, "under Upgrade at least: not shown")
	S.minUpgrade = 0
	BP.LastPlan = { slots = { { pick = { id = 1001 } } } }
	BP.Zone.Clear()
	assert(#BP.Zone.Upgrades() == 0, "an item the plan chases is the plan's, not listed again")
	-- Polestar's quest tracking off (its list empty): the quests are read here
	-- and checked with Polestar's rule.
	BP.LastPlan = nil
	local oldEach = P.Codex.Each
	P.Codex.Each = function(kind, fn)
		if kind == "quest" then for _, q in ipairs({ 9001, 9002, 9003 }) do fn(q) end return end
		return oldEach(kind, fn)
	end
	local asked = {}
	P.QuestDB = { GetAvailableQuests = function() return {} end, PlayerContext = function() return {} end,
		CheckAvailable = function(q) asked[q] = true; return q ~= 9003, nil end }
	BP.Zone.Clear()
	assert(BP.Zone.BuildNow(), "the quests are read")
	local ups2 = BP.Zone.Upgrades()
	assert(#ups2 == 1 and ups2[1].quest == 9001 and asked[9001], "found without Polestar's list, checked with its rule")
	assert(#BP.Zone.GiverLines(9101) == 1, "the giver's line without Polestar's tracking")
	P.QuestDB.CheckAvailable = function() return false, "done" end
	BP.Zone.Clear()
	assert(#BP.Zone.Upgrades() == 0, "a quest you can't take is left out")
	P.Codex.Each = oldEach
	P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit, BP.LastPlan = oldQ, oldN, oldDB, oldMap, oldPlan
	BP.Zone.Clear()
end
print("zone ok")
-- Discover: an item that stays good ("lasts to N") comes first and is named
-- when you leave; a quest your next level opens shows under Soon; hints only
-- hides the item.
do
	local P = Polestar
	local oldQ, oldN, oldDB, oldMap, oldPlan, oldEach = P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit, BP.LastPlan, P.Codex.Each
	local oldLevel, oldTime, oldPrint = UnitLevel, GetTime, BP.Print
	local now, said = 1000, {}
	UnitLevel = function() return 50 end
	GetTime = function() return now end
	BP.Print = function(msg) said[#said + 1] = msg end
	local zq = {
		[9001] = { id = 9001, title = "Zone quest", minLevel = 45, rewards = { 1001 }, start = { npc = { 9101 } } },
		[9004] = { id = 9004, title = "Soon quest", minLevel = 51, rewards = { 1001 }, start = { npc = { 9101 } } },
	}
	P.Codex.Quest = function(id) return zq[id] or oldQ(id) end
	P.Codex.Npc = function(id) if id == 9101 then return { name = "Giver", spawns = { { map = 1434, x = 30, y = 40 } } } end return oldN(id) end
	local codexEach = oldEach
	P.Codex.Each = function(kind, fn)
		if kind == "quest" then for q in pairs(zq) do fn(q) end return end
		return codexEach(kind, fn)
	end
	P.QuestDB = { GetAvailableQuests = function() return {} end, PlayerContext = function() return { level = UnitLevel() } end,
		CheckAvailable = function(q, ctx) local r = zq[q]; if r and r.minLevel and ctx.level < r.minLevel then return false, "level" end return r ~= nil, nil end }
	C_Map.GetBestMapForUnit = function() return 1434 end
	BP.LastPlan = nil
	S.minUpgrade = 0
	-- Nothing you can reasonably get beats the head before 60 (the better one is a raid drop).
	BP.ClearCache(); assert(BP.BuildLongevityNow(), "the catalogue is read")
	assert(BP.LastsTo(1001) == 60, "good until 60, got " .. tostring(BP.LastsTo(1001)))
	BP.Zone.Clear(); BP.Zone.BuildNow()
	local ups = BP.Zone.Upgrades()
	assert(#ups == 1 and ups[1].quest == 9001 and ups[1].lasts == 60, "the zone's upgrade lasts")
	local soon = BP.Zone.Soon()
	assert(#soon == 1 and soon[1].quest == 9004 and soon[1].atLevel == 51, "next level's quest under Soon")
	-- Entering says what is here; leaving after a while names what is still there.
	BP.Zone.OnZone()
	assert(said[#said] and said[#said]:find("1 upgrade for you here", 1, true) and said[#said]:find("lasts to 60", 1, true), "entering: " .. tostring(said[#said]))
	now = now + 600
	C_Map.GetBestMapForUnit = function() return 1 end
	BP.Zone.OnZone()
	local left = false
	for _, m in ipairs(said) do if m:find("Left", 1, true) and m:find("Zone quest", 1, true) then left = true end end
	assert(left, "leaving names what is still there")
	-- A quest at your level that just opened.
	C_Map.GetBestMapForUnit = function() return 1434 end
	UnitLevel = function() return 51 end
	BP.Zone.OnLevel(51)
	assert(said[#said]:find("Level 51: opened 1 upgrade quest", 1, true) and said[#said]:find("Soon quest", 1, true), "level up: " .. tostring(said[#said]))
	-- Hints only: no item name in chat.
	S.discoverHints = "hints"
	assert(not BP.Zone.Short(ups[1], BP.Zone.Hints()):find("Item1001", 1, true), "hints hide the item")
	S.discoverHints = nil
	-- A better quest head at 55: the first one lasts to 54 only.
	UnitLevel = function() return 50 end
	ENV.items[1099] = { inv = 1, req = 55, class = 4, subclass = 1, stats = { int = 40, spi = 30, sp = 40 } }
	ENV.codexItems[1099] = { sources = { { type = "quest", quest = 510 } } }
	BP.ClearCache(); BP.BuildLongevityNow()
	assert(BP.LastsTo(1001) == 54, "replaced at 55, got " .. tostring(BP.LastsTo(1001)))
	ENV.items[1099], ENV.codexItems[1099] = nil, nil
	BP.ClearCache()
	P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit, BP.LastPlan, P.Codex.Each = oldQ, oldN, oldDB, oldMap, oldPlan, oldEach
	UnitLevel, GetTime, BP.Print = oldLevel, oldTime, oldPrint
	BP.Zone.Clear()
end
print("discover ok")
-- The tracker: Details opens on what the pick needs; Guide me takes Polestar's
-- BiS Path tab to the step for this pick.
do
	local dp = ENV.drive(BP)
	local q
	for _, e in ipairs(dp.slots) do if e.src and e.src.row and e.src.row.type == "quest" and not e.have then q = e break end end
	assert(q, "a quest pick")
	local lines = BP.DetailLines(q)
	assert(#lines > 0 and lines[1].head, "details start with a heading")
	local E, P = Polestar.Engine, Polestar
	local oldTabs, oldSel, oldG, oldI, oldGo, oldHide = E.GetTabs, E.SelectTab, E.GetGuide, E.GetStepIndex, E.Goto, P.SetHidden
	local picked, went, shown
	E.GetTabs = function() return { { guideId = "levelling/1" }, { guideId = "lookup/bispath/1" } } end
	E.SelectTab = function(i) picked = i end
	E.GetGuide = function() return { id = "lookup/bispath/1", steps = { { bpFor = 4 }, { bpFor = q.pick.id }, { bpFor = 5 }, { bpFor = q.pick.id } } } end
	E.GetStepIndex = function() return 3 end
	E.Goto = function(i) went = i end
	P.SetHidden = function(h) shown = (h == false) end
	assert(BP.Tracker.GuideMe(q), "guided")
	assert(picked == 2 and went == 4 and shown, "the BiS Path tab, at this pick's next step, window shown")
	E.GetTabs, E.SelectTab, E.GetGuide, E.GetStepIndex, E.Goto, P.SetHidden = oldTabs, oldSel, oldG, oldI, oldGo, oldHide
end
print("tracker ok")
-- Any class, any weapon setup, one spec or two: a plan comes back, and every
-- pick is gear that class can wear, in a slot its setup fills.
do
	local API = ForeverLevelingBiS_API
	local oldSpec, oldLines, oldClass = API.GetSpec, API.GetSpecLines, UnitClass
	local cases = {
		{ "WARRIOR", "twohand" }, { "WARRIOR", "dualwield" }, { "WARRIOR", "shield" }, { "PALADIN", "shield" },
		{ "HUNTER", "twohand" }, { "ROGUE", "dualwield" }, { "PRIEST", "twohand" }, { "PRIEST", "held" },
		{ "SHAMAN", "shield" }, { "MAGE", "twohand" }, { "WARLOCK", "held" }, { "DRUID", "twohand" }, { "DRUID", "onehand" },
	}
	for _, c in ipairs(cases) do
		local classFile, setup = c[1], c[2]
		UnitClass = function() return classFile, classFile end
		API.GetSpec = function() return "main", setup, classFile end
		for _, two in ipairs({ false, true }) do
			API.GetSpecLines = function()
				if two then return { { spec = "main", setup = setup }, { spec = "off", setup = "twohand" } } end
				return { { spec = "main", setup = setup } }
			end
			for _, mode in ipairs(two and { "main", "line:2", "both" } or { "main" }) do
				S.specMode = mode
				BP.ClearCache()
				local cp = ENV.drive(BP)
				assert(cp and cp.slots, classFile .. " " .. setup .. " " .. mode .. ": a plan")
				for _, e in ipairs(cp.slots) do
					if e.pick then
						local rec = ENV.items[e.pick.id]
						assert(BP.Usable(rec, classFile, 60), classFile .. " can wear item " .. e.pick.id)
					end
				end
				assert(BP.LastsTo(1001) ~= false, "lasts-to answers")
			end
		end
	end
	API.GetSpec, API.GetSpecLines, UnitClass = oldSpec, oldLines, oldClass
	S.specMode = "main"
	BP.ClearCache()
end
print("classes ok")
-- Horde as well as Alliance: the other faction's capitals and vendors flip.
do
	local L = Polestar.Lookup
	local oldFac, oldInfo = UnitFactionGroup, L.PlayerInfo
	UnitFactionGroup = function() return "Horde" end
	L.PlayerInfo = function() return { code = "H", race = "Orc", class = "PRIEST", level = 50 } end
	local caps = BP.EnemyCapitals()
	assert(caps[1453] == "Stormwind" and not caps[1454], "Horde: Stormwind is hostile, Orgrimmar is not")
	BP.ClearCache()
	local hp = ENV.drive(BP)
	local neck
	for _, e in ipairs(hp.slots) do if e.slot.key == "neck" then neck = e end end
	assert(neck and neck.pick and neck.pick.id == 1008 and neck.pick.src, "the Horde vendor's neck is offered to the Horde")
	UnitFactionGroup, L.PlayerInfo = oldFac, oldInfo
	BP.ClearCache()
	local ap = ENV.drive(BP)
	for _, e in ipairs(ap.slots) do
		assert(not (e.pick and e.pick.id == 1008 and e.pick.src), "and not to the Alliance")
	end
end
print("factions ok")
-- The tracker is held by its top-left corner: it grows downward.
do
	BP.Tracker.Show()
	BP.Tracker.PinTop()
	local t = BP.Account().tracker
	assert(t.point == "TOPLEFT" and t.rel == "BOTTOMLEFT", "held by its top-left corner")
	BP.ResetUI()
	assert(BP.Account().tracker.point == "TOPLEFT", "reset puts it back, still held by the corner")
end
print("tracker position ok")
-- The list opens as an accordion: one pick at a time, its details under it;
-- its Guide me makes it the tracker's pick.
do
	local tp = ENV.drive(BP)
	BP.Tracker.Show()
	local cur = BP.Tracker.Current()
	BP.Tracker.Refresh()
	local other = BiSPathTracker.rows[1] and BiSPathTracker.rows[1].entry -- the first in NEXT
	assert(cur and other, "a current pick and another")
	local t = BP.Account().tracker
	t.open = other.pick.id
	BP.Tracker.Refresh()
	local f = BiSPathTracker
	assert(f.accGuide and f.accGuide:IsShown(), "the open row has Guide me")
	f.accGuide._scripts.OnClick(f.accGuide)
	assert(t.focus == other.pick.id and t.open == nil, "Guide me: that pick is the tracker's now")
	assert(BP.Tracker.Current().pick.id == other.pick.id, "and current")
	t.focus = nil
end
print("accordion ok")
-- Show all: every pick can be looked over without changing the current one.
do
	ENV.drive(BP)
	BP.Tracker.Show()
	BP.Tracker.ListMax = 3
	local function visible() local n = 0 for _, r in ipairs(BiSPathTracker.rows) do if r:IsShown() then n = n + 1 end end return n end
	BP.Account().tracker.allNext = nil
	BP.Tracker.Refresh()
	assert(visible() == 3 and BiSPathTracker.more:IsShown(), "three, and Show all")
	local before = BP.Tracker.Current()
	BiSPathTracker.more._scripts.OnClick(BiSPathTracker.more)
	assert(BP.Account().tracker.allNext and visible() > 3, "all of them")
	assert(BP.Tracker.Current() == before, "the current pick stays")
	BiSPathTracker.more._scripts.OnClick(BiSPathTracker.more)
	assert(not BP.Account().tracker.allNext and visible() == 3, "Show fewer folds it back")
	BP.Tracker.ListMax = nil
end
print("show all ok")
-- Chat lines, caught for the tests below.
local function catchChat(fn)
	local out, old = {}, DEFAULT_CHAT_FRAME.AddMessage
	DEFAULT_CHAT_FRAME.AddMessage = function(_, m) out[#out + 1] = m end
	local ok, err = pcall(fn)
	DEFAULT_CHAT_FRAME.AddMessage = old
	assert(ok, err)
	return table.concat(out, "\n")
end

-- Dungeons: inside one, what drops there that is an upgrade, your plan's
-- picks first, boss by boss; the tracker's section is the dungeon's.
do
	local P = Polestar
	local M = BP.Moments
	S.minUpgrade = 0
	local oldInst, oldEach, oldCompat, oldPlan = P.Codex.Instance, P.Codex.Each, P.Compat, BP.LastPlan
	local strat = { key = "strat", kind = "dungeon", name = "Stratholme", map = 329,
		bosses = { { name = "Baron Rivendare", npc = 901, items = { 1004, 1009, 1003, 1005 } } } }
	P.Codex.Instance = function(k) if k == "strat" then return strat end return oldInst(k) end
	P.Codex.Each = function(kind, fn) if kind == "instance" then fn("mc"); fn("strat") return end return oldEach(kind, fn) end
	P.Compat = setmetatable({ GetInstanceMapID = function() return 329 end }, { __index = oldCompat })
	BP.LastPlan = { slots = { { pick = { id = 1009 }, slot = { key = "wrist", label = "Wrist", inv = 9 }, gainPct = 12,
		src = { kind = "dungeons", row = { type = "drop", instance = "strat" } } } } }
	M.ClearDungeon()
	assert(M.Instance() == strat, "the dungeon you are in, by its map")
	local ups = M.DungeonUpgrades()
	assert(#ups == 2, "the ring and the wrist; the leather is not for a priest")
	assert(ups[1].item == 1009 and ups[1].planned and ups[1].boss == "Baron Rivendare", "the plan's pick first, with its boss")
	assert(ups[2].item == 1004 and ups[2].chance == 12, "then the rest, with the drop chance")
	local said = catchChat(M.OnEnter)
	-- Items as links: hover or click them in chat.
	assert(said:find("Stratholme: Wrist |cffffffff|Hitem:1009|h[Item1009]|h|r (your pick, BiS; Baron Rivendare) drops here", 1, true)
		and said:find("1 more upgrade: |cffffffff|Hitem:1004|h[Item1004]|h|r", 1, true), "a line on the way in, your BiS by name: " .. said)
	assert(M.RollText(1009):find("BiS", 1, true) and M.RollText(1009):find("Need", 1, true), "a roll for your BiS says so")
	BP.Tracker.Show(); BP.Tracker.Refresh()
	assert(BP.Tracker.Tab() == "here", "going in opens the Here tab")
	assert(BiSPathTracker.tabButtons.here.label:GetText() == "Here: Stratholme", "the Here tab is the dungeon's")
	-- Every drop for your spec, boss by boss: upgrades first, then the rest.
	local loot = M.DungeonLoot()
	assert(#loot == 1 and loot[1].name == "Baron Rivendare", "one boss")
	local ids = {}
	for _, it in ipairs(loot[1].items) do ids[#ids + 1] = it.item .. (it.up and "+" or "") end
	assert(table.concat(ids, " ") == "1009+ 1004+ 1005", "plan pick, upgrade, then the ring that isn't one; no leather: " .. table.concat(ids, " "))
	local notUp
	for _, r in ipairs(BiSPathTracker.zrows) do if r:IsShown() and r.up and r.up.notUp then notUp = r end end
	assert(notUp and notUp.up.item == 1005 and notUp.gain:GetText() == "no gain", "listed, marked no gain")
	assert(BiSPathTracker.bossHeads[1].label:GetText() == "Baron Rivendare", "under its boss")
	-- Your BiS is tagged and lit; a slot's runner-up is tagged 2nd.
	local M2 = BP.Moments
	local rk, pk = M2.PlanRank(1009)
	assert(rk == 1 and pk, "the wrist: the slot's best by score, and the plan's pick")
	local bis
	for _, r in ipairs(BiSPathTracker.zrows) do if r:IsShown() and r.up and r.up.item == 1009 then bis = r end end
	assert(bis and bis.badge:IsShown() and bis.badge.label:GetText() == "BiS" and bis.bar:IsShown(), "its row: the BiS tag and bar")
	local altId
	for _, e in ipairs(BP.LastPlan.slots) do if e.pick and e.alts and e.alts[1] and M2.PlanRank(e.alts[1].id) == 2 then altId = e.alts[1].id end end
	assert(altId == nil or M2.PlanRank(altId) == 2, "a runner-up: 2nd")
	for _, r in ipairs(BiSPathTracker.zrows) do
		local rr, pp = nil, false
		if r:IsShown() and r.up then rr, pp = M2.PlanRank(r.up.item) end
		if r:IsShown() and r.up and not rr and not pp then assert(not r.badge:IsShown() and not r.bar:IsShown(), "others: no mark") end
		if r:IsShown() and r.up and rr == 2 and not pp then assert(r.badge.label:GetText() == "2nd" and not r.bar:IsShown(), "a 2nd not picked: tagged, not lit") end
	end
	-- A pick that isn't the slot's best (a better one left out by settings): "Pick", lit.
	local fakeRow = { mark = BiSPathTracker.zrows[1].mark, bar = BiSPathTracker.zrows[1].bar, badge = BiSPathTracker.zrows[1].badge,
		gain = BiSPathTracker.zrows[1].gain, name = BiSPathTracker.zrows[1].name }
	-- With raids off, BiS is pre-raid BiS: Molten Core's head isn't counted.
	for _, e in ipairs(BP.LastPlan.slots) do
		if e.slot.key == "head" and e.top then
			for _, tid in ipairs(e.top) do assert(tid ~= 1002 or S.content.raids, "raids off: the raid head isn't BiS") end
		end
	end
	BP.Tracker.Mark(fakeRow, nil, true)
	assert(fakeRow.badge.label:GetText() == "Pick" and fakeRow.bar:IsShown(), "a pick below BiS: Pick, lit")
	BP.Tracker.Mark(fakeRow, 2, true)
	assert(fakeRow.badge.label:GetText() == "2nd" and fakeRow.bar:IsShown(), "a 2nd-best pick (Robes of the Exalted): 2nd, lit")
	BP.Tracker.Refresh()
	assert(BiSPathTracker.bossHeads[1].count:GetText() == "2 upgrades", "its upgrades counted")
	-- Upgrades only: the "no gain" ring goes, the upgrades stay.
	S.hereUpOnly = true
	BP.Tracker.Refresh()
	local noGain, ups2 = 0, 0
	for _, r in ipairs(BiSPathTracker.zrows) do
		if r:IsShown() and r.up then if r.up.notUp then noGain = noGain + 1 else ups2 = ups2 + 1 end end
	end
	assert(noGain == 0 and ups2 == 2 and BiSPathTracker.upSwitch:IsShown(), "upgrades only: " .. noGain .. " no-gain rows, " .. ups2 .. " upgrades")
	S.hereUpOnly = nil
	BP.Tracker.Refresh()
	M.MarkKilled("Baron Rivendare")
	assert(M.DungeonLoot()[1].killed and BiSPathTracker.bossHeads[1].count:GetText() == "down", "a boss down says so")
	-- Out again: back to Plan (it was opened for you); kills kept for the run back.
	P.Compat = setmetatable({ GetInstanceMapID = function() return nil end }, { __index = oldCompat })
	M.OnEnter()
	assert(BP.Tracker.Tab() == "plan", "out again: the Plan tab")
	assert(M.Killed("Baron Rivendare"), "a death's run back keeps the kills")
	BP.Tracker.SetTab("here"); BP.Tracker.SetTab("plan")
	-- A pick ranked 3rd in its slot (a trinket past the top two) still gets a line.
	local oldUps = M.DungeonUpgrades
	M.DungeonUpgrades = function() return { { item = 1009, slot = "Trinket", boss = "Baron Rivendare", planned = true, picked = true, rank = 3, points = 23 } } end
	P.Compat = setmetatable({ GetInstanceMapID = function() return 329 end }, { __index = oldCompat })
	local said3 = catchChat(M.OnEnter)
	assert(said3:find("(your pick, 3rd; Baron Rivendare)", 1, true), "a 3rd-ranked pick: " .. said3)
	M.DungeonUpgrades = oldUps
	P.Compat = setmetatable({ GetInstanceMapID = function() return nil end }, { __index = oldCompat })
	M.OnEnter()
	M.ForgetKills()
	P.Codex.Instance, P.Codex.Each, P.Compat, BP.LastPlan = oldInst, oldEach, oldCompat, oldPlan
	M.ClearDungeon()
end
print("dungeon ok")

-- The Dungeons tab: the places your plan runs, their bosses' drops for your
-- plan and your upgrades; a search across them.
do
	local P, J = Polestar, BP.Journal
	S.minUpgrade = 0
	local oldInst, oldEach, oldPlan = P.Codex.Instance, P.Codex.Each, BP.LastPlan
	local strat = { key = "strat", kind = "dungeon", name = "Stratholme", map = 329, levels = { 45, 55, 60 },
		bosses = { { name = "Baron Rivendare", npc = 901, items = { 1004, 1003, 1005 } } } }
	local mc = { key = "mc", kind = "raid", name = "Molten Core", map = 409, levels = { 60, 60, 60 },
		bosses = { { name = "Ragnaros", npc = 11502, items = { 1006 } } } }
	P.Codex.Instance = function(k) if k == "strat" then return strat elseif k == "mc" then return mc end return oldInst(k) end
	P.Codex.Each = function(kind, fn) if kind == "instance" then fn("mc"); fn("strat") return end return oldEach(kind, fn) end
	local d = J.Instances("dungeon")
	assert(#d == 1 and d[1].rec == strat and J.Range(d[1]) == "55–60" and d[1].entry == 45, "dungeons only: entry level, then the range")
	assert(#J.Instances("raid") == 1, "raids apart")
	assert(J.Drop(1004, 901).fit == "up", "the ring: an upgrade")
	assert(J.Drop(1003, 901).fit == "no", "leather: not for a priest")
	assert(J.Drop(1005, 901).fit == "spec", "the other ring: for your spec, no gain")
	assert(J.Shows(J.Drop(1004, 901)) and not J.Shows(J.Drop(1005, 901)) and not J.Shows(J.Drop(1003, 901)),
		"upgrades shown; no gain and not for you left to FLBiS")
	-- No plan: no runs.
	BP.LastPlan = nil
	assert(#J.PlanInstances() == 0, "no plan, no runs")
	-- A plan with a pick from Stratholme: it's a run; Molten Core isn't.
	BP.LastPlan = { slots = {
		{ slot = { key = "finger1", label = "Ring" }, pick = { id = 1004 }, src = { row = { instance = "strat" } } },
		{ slot = { key = "neck", label = "Neck" }, pick = { id = 1013 }, src = { row = { instance = "strat" } } },
	} }
	local runs = J.PlanInstances()
	assert(#runs == 1 and runs[1].rec == strat and runs[1].picks == 2 and runs[1].group == "plan", "Stratholme, for two picks")
	assert(J.ForPlan(J.Drop(1004, 901)), "the ring: your plan's pick")
	-- Opened from elsewhere (Onyxia for her attunement): it joins the list.
	J.state.extra = "mc"
	runs = J.PlanInstances()
	assert(#runs == 2 and runs[2].rec == mc and runs[2].group == "opened", "an opened place after your runs")
	J.state.extra = nil
	local hits = J.Search("baron")
	assert(#hits == 1 and hits[1].d.id == 1004, "a boss's name brings its drops for you: " .. #hits)
	-- Your plan only: the pick stays, an upgrade that isn't one goes; kept.
	local withRing = BP.LastPlan
	BP.LastPlan = { slots = { { slot = { key = "neck", label = "Neck" }, pick = { id = 1013 }, src = { row = { instance = "strat" } } } } }
	J.SetShow("plan")
	assert(S.journalShow == "plan" and J.Show() == "plan", "kept")
	assert(not J.Shows(J.Drop(1004, 901)), "an upgrade off your plan: hidden")
	J.SetShow("up")
	assert(S.journalShow == nil and J.Shows(J.Drop(1004, 901)), "all upgrades: back, the default stored as nothing")
	BP.LastPlan = withRing
	assert(#J.Search("ragnaros") == 0 and #J.Search("ragnaros", true) <= 1, "your runs only, unless asked for every place")
	BP.Toggle("dungeons")
	J.state.kind = "dungeon"; J.Render()
	assert(J.state.kind == "plan" and J.state.sel == "strat", "the first run chosen")
	J.state.query = "rivendare"; J.Render()
	J.state.query = nil
	-- A drop opens in place, with Guide me, as the tracker's rows do; again, it closes.
	J.Render()
	local row = J.ui.drops.items[1]
	assert(row and row:IsShown() and row.d and row.d.id == 1004, "a drop row: the pick first")
	row._scripts.OnClick(row)
	assert(J.state.open and J.ui.detail and J.ui.detail:IsShown() and J.ui.detail.guide, "opened: its lines, Guide me and Link in chat")
	row = J.ui.drops.items[1]
	row._scripts.OnClick(row)
	assert(J.state.open == nil and not J.ui.detail:IsShown(), "clicked again: closed")
	-- Trash: the place's other mobs' drops (from the items' sources), after its bosses.
	local oldNpc, oldItem = P.Codex.Npc, P.Codex.Item
	P.Codex.Npc = function(id)
		if id == 950 then return { name = "Skeletal Guardian", instance = "strat" } end
		if id == 951 then return { name = "Baron's double", instance = "strat", boss = true } end
		return oldNpc(id)
	end
	P.Codex.Item = function(id)
		if id == 1013 then return { sources = { { type = "drop", npc = 950, instance = "strat", chance = 3 }, { type = "drop", npc = 951, instance = "strat", chance = 20 } } } end
		if id == 1009 then return { sources = { { type = "drop", npc = 950, instance = "strat", chance = 0.02 } } } end
		return oldItem(id)
	end
	J.ForgetTrash(); J.BuildTrash()
	local t = J.Trash(strat)
	assert(t and #t.items == 1 and t.items[1] == 1013 and t.mobOf[1013] == "Skeletal Guardian",
		"trash: the mob's drop at 1% or better, not a boss mob's, not a world drop at 0.02%")
	local found = false
	for _, h in ipairs(J.Search("Item1013")) do if h.boss.trash and h.d.id == 1013 then found = true end end
	assert(found, "a search finds trash drops too")
	P.Codex.Npc, P.Codex.Item = oldNpc, oldItem
	J.ForgetTrash()
	BP.Toggle("plan")
	P.Codex.Instance, P.Codex.Each, BP.LastPlan = oldInst, oldEach, oldPlan
end

-- A place in parts: Blackrock Spire's Lower and Upper (behind the Seal of
-- Ascension) list apart, each with its own picks; the key card only on Upper.
do
	local P, J = Polestar, BP.Journal
	local oldInst, oldEach, oldNpc, oldPlan = P.Codex.Instance, P.Codex.Each, P.Codex.Npc, BP.LastPlan
	local omokk = { name = "Highlord Omokk", npc = 9196, items = { 1004 } }
	local drakk = { name = "General Drakkisath", npc = 10363, items = { 1013 } }
	local brs = { key = "blackrock-spire", kind = "dungeon", name = "Blackrock Spire", map = 229, levels = { 48, 53, 60 }, bosses = { omokk, drakk } }
	P.Codex.Instance = function(k) if k == "blackrock-spire" then return brs end return oldInst(k) end
	P.Codex.Each = function(kind, fn) if kind == "instance" then fn("blackrock-spire") return end return oldEach(kind, fn) end
	P.Codex.Npc = function(id)
		if id == 9196 then return { name = "Highlord Omokk", instance = "blackrock-spire" } end
		if id == 10363 then return { name = "General Drakkisath", instance = "blackrock-spire" } end
		return oldNpc(id)
	end
	assert(J.WingOf(brs, omokk)[2] == "Lower" and J.WingOf(brs, drakk)[2] == "Upper", "Lower and Upper by the Seal's bosses")
	BP.LastPlan = { slots = { { slot = { key = "finger1", label = "Ring" }, pick = { id = 1004 }, src = { row = { type = "drop", instance = "blackrock-spire", src = { npc = 9196 } } } } } }
	local runs = J.PlanInstances()
	assert(#runs == 1 and runs[1].name == "Blackrock Spire: Lower" and runs[1].picks == 1 and #runs[1].part.bosses == 1, "only Lower, for its pick")
	BP.LastPlan = { slots = {
		{ slot = { key = "finger1", label = "Ring" }, pick = { id = 1004 }, src = { row = { type = "drop", instance = "blackrock-spire", src = { npc = 9196 } } } },
		{ slot = { key = "neck", label = "Neck" }, pick = { id = 1013 }, src = { row = { type = "drop", instance = "blackrock-spire", src = { npc = 10363 } } } },
	} }
	runs = J.PlanInstances()
	assert(#runs == 2 and runs[2].name == "Blackrock Spire: Upper", "both parts, Lower first")
	if BiSPathFrame then
		BP.Toggle("dungeons")
		J.state.kind, J.state.sel, J.state.query = "plan", "blackrock-spire#1", nil
		assert(pcall(J.Render))
		assert(not (J.ui.lock and J.ui.lock:IsShown()), "Lower: no key card")
		J.state.sel = "blackrock-spire#2"
		assert(pcall(J.Render))
		assert(J.ui.lock and J.ui.lock:IsShown(), "Upper: the Seal of Ascension's card")
		-- Asked for by the place's own key (from the Plan tab): its first part.
		J.state.sel = "blackrock-spire"
		assert(pcall(J.Render) and J.state.sel == "blackrock-spire#1", "the place's key: its first part")
		BP.Toggle("plan")
	end
	-- Inside: which part you're in, by the area, then the floor a part's boss
	-- died on, then the last boss down. The tracker's Here tab opens that
	-- part and folds the other; the Dungeons tab lists it as "You're here".
	local M, T = BP.Moments, BP.Tracker
	local oldCompat, oldMap, oldSub, oldMini = P.Compat, C_Map.GetBestMapForUnit, GetSubZoneText, GetMinimapZoneText
	local sub, floor = "Hordemar City", 250
	P.Compat = setmetatable({ GetInstanceMapID = function() return 229 end }, { __index = oldCompat })
	GetSubZoneText = function() return sub end
	GetMinimapZoneText = function() return "" end
	C_Map.GetBestMapForUnit = function() return floor end
	BP.Account().partFloors = nil
	M.ClearDungeon(); M.ForgetKills()
	assert(M.Instance() == brs and M.PartHere()[2] == "Lower", "Hordemar City: Lower")
	local hereRun
	for _, e in ipairs(J.PlanInstances()) do if e.group == "here" then hereRun = e end end
	assert(hereRun and hereRun.key == "blackrock-spire#1" and hereRun.name == "Blackrock Spire: Lower", "the Dungeons tab: Lower is here")
	for _, e in ipairs(BP.LastPlan.slots) do e.src.kind = "dungeons" end
	if BiSPathTracker then
		T.Show(); T.SetTab("here")
		local heads = BiSPathTracker.heads
		assert(BiSPathTracker.tabButtons.here.label:GetText() == "Here: Blackrock Spire  ·  Lower", "the tab names the part")
		assert(not (heads.part1 and heads.part1:IsShown()), "Lower: no header, the tab names it")
		assert(heads.part2:IsShown() and heads.part2.isFolded, "Upper: folded at the bottom")
		local names = {}
		for _, h in ipairs(BiSPathTracker.bossHeads or {}) do if h:IsShown() then names[#names + 1] = h.label:GetText() end end
		assert(table.concat(names, ",") == "Highlord Omokk", "only Lower's bosses: " .. table.concat(names, ","))
		heads.part2._scripts.OnClick(heads.part2)
		assert(not heads.part2.isFolded, "a click opens Upper")
		names = {}
		for _, h in ipairs(BiSPathTracker.bossHeads or {}) do if h:IsShown() then names[#names + 1] = h.label:GetText() end end
		assert(table.concat(names, ",") == "Highlord Omokk,General Drakkisath", "both now: " .. table.concat(names, ","))
	end
	-- Sized smaller from the grip: the body grows no taller, it scrolls.
	if BiSPathTracker then
		local f, w = BiSPathTracker, S.tracker and S.tracker.w or 270
		T.Sized(w + 20, 300, 300)
		assert(T.MaxBody() >= 320, "only wider: the height stays automatic")
		T.Sized(w, 28 + T.TabsHeight() + 80, 300)
		assert(T.MaxBody() == 80 and f.shownH <= 80, "dragged to 80: " .. tostring(T.MaxBody()) .. ", " .. tostring(f.shownH))
		T.AutoHeight()
		assert(T.MaxBody() >= 320, "right-click: automatic again")
	end
	-- An area it doesn't know, on a floor it hasn't seen: it can't tell.
	sub = "Somewhere"
	assert(M.PartHere() == nil, "unknown area and floor: no part")
	if BiSPathTracker then
		T.Refresh()
		assert(BiSPathTracker.heads.part1:IsShown() and not BiSPathTracker.heads.part1.isFolded and not BiSPathTracker.heads.part2.isFolded, "can't tell: both open, under headers")
	end
	-- Drakkisath down here: this floor is Upper's, for good.
	M.MarkKilled("General Drakkisath")
	assert(M.PartHere()[2] == "Upper" and BP.Account().partFloors["blackrock-spire"][250] == 2, "the floor learned: Upper")
	M.ForgetKills()
	assert(M.PartHere()[2] == "Upper", "next visit, the floor still says Upper")
	-- A Lower boss down on the same floor: the floor is no answer; the last kill is.
	-- The floor learned beats the area's name (the names aren't checked on Forever).
	sub = "Hordemar City"
	assert(M.PartHere()[2] == "Upper", "a learned floor first")
	sub = "Somewhere"
	M.MarkKilled("Highlord Omokk")
	assert(BP.Account().partFloors["blackrock-spire"][250] == false and M.PartHere()[2] == "Lower", "a shared floor: by the last kill")
	-- Another place's area names don't count here.
	floor, sub = 999, "Warpwood Quarter"
	M.ForgetKills()
	assert(M.PartHere() == nil, "Dire Maul's East quarter: no part of Blackrock Spire")
	if BiSPathTracker then T.SetTab("plan") end
	M.ForgetKills(); BP.Account().partFloors = nil
	P.Compat, C_Map.GetBestMapForUnit, GetSubZoneText, GetMinimapZoneText = oldCompat, oldMap, oldSub, oldMini
	M.ClearDungeon()
	P.Codex.Instance, P.Codex.Each, P.Codex.Npc, BP.LastPlan = oldInst, oldEach, oldNpc, oldPlan
	J.state.sel = nil
end
print("dungeon parts ok")
print("journal ok")

-- Another class's gear stays out: Naxxramas's Frostfire pieces (a Mage quest,
-- and a bare row for its Argent Dawn standing) are no route for a priest.
do
	local quest = { type = "quest", available = false, why = "class", src = { type = "quest", quest = 9098 } }
	local repRow = { type = "rep", available = false, why = "reputation", src = { type = "rep", faction = 529, standing = 6 } }
	assert(BP.ClassLocked({ repRow, quest }), "a source marked for another class: the item is that class's")
	assert(not BP.ClassLocked({ repRow }), "a reputation row alone isn't a class lock")
	assert(BP.GateOnly(repRow, { repRow, quest }), "a bare reputation row beside a quest is the quest's standing")
	local vendorRep = { type = "rep", why = "reputation", src = { type = "rep", faction = 529, standing = 6, npc = 10857 } }
	assert(not BP.GateOnly(vendorRep, { vendorRep, quest }), "a quartermaster's row is a real source")
	assert(not BP.GateOnly(repRow, { repRow }), "alone, a reputation row stands")
end
print("class lock ok")


-- Loot rolls: a line for an upgrade or a plan pick, none for gear you can't wear.
do
	local M = BP.Moments
	local oldPlan = BP.LastPlan
	S.minUpgrade = 0
	BP.LastPlan = { slots = { { pick = { id = 1009 }, slot = { key = "wrist", label = "Wrist", inv = 9 }, gainPct = 12, src = { kind = "dungeons" } } } }
	assert(M.RollText(1009):find("BiS", 1, true) and M.RollText(1009):find("+12%", 1, true), "a plan pick: BiS, say Need")
	assert(M.RollText(1004):find("%%"), "an upgrade: by how much")
	assert(M.RollText(1003) == nil, "leather on a priest: nothing")
	GetLootRollItemLink = function() return "|Hitem:1004::|h[Ring]|h" end
	local said = catchChat(function() M.OnRoll(7) end)
	assert(said:find("BiS Path", 1, true), "no roll frame: the line in chat")
	S.rollTips = false
	assert(catchChat(function() M.OnRoll(8) end) == "", "turned off: nothing")
	S.rollTips = nil
	GetLootRollItemLink = nil
	BP.LastPlan = oldPlan
end
print("rolls ok")

-- Keep: a pick and a craft pick's reagents are named on their tooltips and at
-- a vendor; selling one asks to buy it back.
do
	local M = BP.Moments
	local oldPlan = BP.LastPlan
	BP.LastPlan = { slots = {
		{ pick = { id = 1006 }, slot = { key = "mainhand", label = "Main hand", inv = 16 }, gainPct = 30,
			src = { kind = "crafting", row = { type = "craft", src = { spell = 77 } } } },
		{ pick = { id = 1001 }, slot = { key = "head", label = "Head", inv = 1 }, gainPct = 5, src = { kind = "quests" } } } }
	local kept = M.Kept()
	assert(kept[1006] and kept[1006].pick and kept[2002] and kept[2002].reagent == 6, "the pick, and its reagent")
	assert(select(1, M.KeepText(2002)):find("reagent", 1, true), "the reagent's tooltip line")
	assert(M.KeepText(1001) == nil, "not on gear you wear")
	local bag = { [1] = { itemID = 2002, stackCount = 6 } }
	C_Container = { GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end,
		GetContainerItemInfo = function(b, i) return b == 0 and bag[i] or nil end }
	GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 50 end
	local said = catchChat(M.OnMerchant)
	assert(said:find("Don't sell", 1, true) and said:find("Item2002", 1, true), "named at the vendor: " .. said)
	bag[1] = nil
	GetNumBuybackItems = function() return 1 end
	GetBuybackItemLink = function() return "|Hitem:2002::|h[Runecloth]|h" end
	GetBuybackItemInfo = function() return "Runecloth", nil, 300 end
	said = catchChat(M.OnBags)
	assert(said:find("buy it back", 1, true), "sold: asked to buy it back")
	M.MerchantClosed()
	C_Container, GetItemInfo, GetNumBuybackItems, GetBuybackItemLink, GetBuybackItemInfo = nil, nil, nil, nil, nil
	-- The tracker counts a craft pick's reagents.
	assert(BP.NowText(BP.LastPlan.slots[1]):find("Item2002 0/6", 1, true) or BP.NowText(BP.LastPlan.slots[1]):find("Runecloth 0/6", 1, true),
		"reagents counted: " .. BP.NowText(BP.LastPlan.slots[1]))
	BP.LastPlan = oldPlan
end
print("keep ok")

-- Drift: equip something better, and a pick for that slot it outdoes leaves the plan.
do
	local M = BP.Moments
	local FLB = ForeverLevelingBiS_API
	local oldGain, oldPlan = FLB.GetGain, BP.LastPlan
	S.minUpgrade = 5
	BP.LastPlan = { slots = {
		{ pick = { id = 1010 }, slot = { key = "hands", label = "Hands", inv = 10 }, gainPct = 20, src = { kind = "quests" } },
		{ pick = { id = 1009 }, slot = { key = "wrist", label = "Wrist", inv = 9 }, gainPct = 20, src = { kind = "quests" } } } }
	-- Still loading (nil): no answer, nothing leaves the plan.
	FLB.GetGain = function(id, line) if id == 1010 then return nil end return oldGain(id, line) end
	GetInventoryItemID = function() return 4242 end
	assert(#M.CheckDrift(10) == 0 and not BP.LastPlan.slots[1].small, "loading: the pick stays")
	FLB.GetGain = function(id, line) if id == 1010 then return -2 end return oldGain(id, line) end
	assert(#M.CheckDrift(1) == 0, "another slot: nothing")
	local said = catchChat(function() assert(#M.CheckDrift(10) == 1, "the hands pick goes") end)
	local e = BP.LastPlan.slots[1]
	assert(e.small and e.passedBy == 4242 and not BP.LastPlan.slots[2].small, "marked outdone, the wrist stays")
	assert(said:find("no longer worth it", 1, true), "and chat says so")
	FLB.GetGain, GetInventoryItemID, BP.LastPlan = oldGain, nil, oldPlan
	S.minUpgrade = 0
end
print("drift ok")

-- Progress: each level's gear is compared with the level before.
do
	local M = BP.Moments
	S.progress = nil
	local worn = 1001
	GetInventoryItemLink = function(_, inv) if inv == 1 then return worn end end
	assert(M.MarkLevel(59) == nil, "the first mark: nothing to compare")
	worn = 1002
	local text = M.MarkLevel(60)
	assert(text and text:find("better than at level 59", 1, true), "a level later: " .. tostring(text))
	GetInventoryItemLink = nil
	S.progress = nil
end
print("progress ok")

-- Last chance: a quest that goes grey within two levels says so.
do
	assert(BP.GreyAt(45, 50) == 57 and BP.GreyAt(45, 58) == 59 and BP.GreyAt(55, 50) == nil, "the Classic grey rule")
	local oldLevel, oldQ = UnitLevel, Polestar.Codex.Quest
	UnitLevel = function() return 55 end
	Polestar.Codex.Quest = function(id) if id == 9301 then return { id = 9301, level = 45, title = "Old quest" } end return oldQ(id) end
	local e = { pick = { id = 1001 }, src = { row = { type = "quest", src = { quest = 9301 } } } }
	assert(BP.Tracker.GreyAt(e) == 57, "grey at 57, two levels away")
	UnitLevel = function() return 50 end
	assert(BP.Tracker.GreyAt(e) == nil, "seven levels away: not yet")
	UnitLevel, Polestar.Codex.Quest = oldLevel, oldQ
end
print("last chance ok")

-- Your other characters: unbound upgrades they hold, for this character.
do
	local A = BP.Alts
	S.minUpgrade = 0
	UnitName = function() return "Me" end
	GetRealmName = function() return "Forever" end
	BiSPathDB.chars = { ["Forever-Alt"] = { name = "Alt", realm = "Forever", faction = "Alliance", class = "MAGE", bags = { [1009] = 1, [1003] = 1 } },
		["Forever-Enemy"] = { name = "Enemy", realm = "Forever", faction = "Horde", bags = { [1004] = 1 } } }
	A.Clear()
	local ups = A.Upgrades()
	assert(#ups == 1 and ups[1].item == 1009 and ups[1].owner == "Alt" and ups[1].where == "bags", "the wrist, not the leather or the Horde's ring")
	local said = catchChat(A.Announce)
	assert(said:find("Mail it over", 1, true), "a line in chat: " .. said)
	C_Container = { GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
		GetContainerItemInfo = function() return { itemID = 1004, stackCount = 1, isBound = false } end }
	local me = A.Record(false)
	assert(me.bags[1004] == 1 and BiSPathDB.chars["Forever-Me"] == me, "this character's bags are written down")
	C_Container, UnitName, GetRealmName = nil, nil, nil
	BiSPathDB.chars = nil
	A.Clear()
end
print("alts ok")
-- Chat: All, Important or Off; the old on/off switch still counts.
do
	local said = {}
	local oldPrint = BP.Print
	BP.Print = function(m) said[#said + 1] = m end
	S.chatLevel = nil; S.discoverChat = nil
	assert(BP.Note("a") and BP.Note("b", true) and #said == 2, "All: everything")
	S.chatLevel = "important"
	assert(not BP.Note("c") and BP.Note("d", true) and #said == 3, "Important: only important notes")
	S.chatLevel = "off"
	assert(not BP.Note("e", true) and #said == 3, "Off: nothing")
	S.chatLevel = nil; S.discoverChat = false
	assert(BP.ChatLevel() == "off", "the old switch off reads as Off")
	S.discoverChat = nil
	BP.Print = oldPrint
end
print("chat levels ok")

-- A new level is one line: the gear's progress with what it opened here.
do
	local said = {}
	local oldPrint = BP.Print
	BP.Print = function(m) said[#said + 1] = m end
	BP.Zone.OnLevel(51, "gear +5% better than at level 50")
	assert(#said == 1 and said[1]:find("Level 51: gear +5%", 1, true), "one line: " .. tostring(said[1]))
	BP.Print = oldPrint
end
print("level line ok")

-- Settings tab: every switch reads back what it was set to.
do
	BP.Toggle("settings")
	for _, def in ipairs(BP.SETTINGS) do
		if def.bind then
			for _, c in ipairs(def.choices) do
				def.bind[2](c[1])
				assert(def.bind[1]() == c[1], def.label .. ": " .. tostring(c[1]))
			end
			def.bind[2](def.default or def.choices[1][1]) -- back to the default
		end
	end
	assert(S.zoneUpgrades == nil and S.chatLevel == nil and S.trackerCombat == nil, "defaults are stored as nothing")
	assert(S.trackerIdle == nil and S.trackerRaid == nil and S.trackerFadeAlpha == nil, "fade defaults are stored as nothing")
	BP.Toggle("plan")
end
print("settings ok")

-- Tracker: sections fold; a zone row opens in place; it scrolls past its height.
do
	ENV.drive(BP)
	BP.Tracker.Show()
	local t = BP.Account().tracker
	local function visible() local n = 0 for _, r in ipairs(BiSPathTracker.rows) do if r:IsShown() then n = n + 1 end end return n end
	t.fold = nil; BP.Tracker.Refresh()
	assert(visible() > 0, "NEXT open: its rows")
	t.fold = { next = true }; BP.Tracker.Refresh()
	assert(visible() == 0 and BiSPathTracker.listHead:IsShown(), "NEXT folded: the heading, no rows")
	t.fold = nil
	-- A zone row opens in place, with the item's link.
	local P = Polestar
	local oldQ, oldN, oldDB, oldMap = P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit
	P.Codex.Quest = function(id) if id == 9001 then return { id = 9001, title = "Zone quest", rewards = { 1004 }, start = { npc = { 9101 } } } end return oldQ(id) end
	P.Codex.Npc = function(id) if id == 9101 then return { name = "Giver", spawns = { { map = 1434, x = 30, y = 40 } } } end return oldN(id) end
	P.QuestDB = { GetAvailableQuests = function() return { 9001 } end }
	C_Map.GetBestMapForUnit = function() return 1434 end
	S.minUpgrade = 0
	local keepPlan = BP.LastPlan
	BP.LastPlan = nil -- the zone list shows with no plan too (and none of its items is a pick)
	BP.Zone.Clear(); BP.Tracker.SetTab("here")
	local zr = BiSPathTracker.zrows and BiSPathTracker.zrows[1]
	assert(zr and zr:IsShown(), "the zone's upgrade row")
	zr._scripts.OnClick(zr)
	assert(t.zopen == "q:" .. zr.up.item and BiSPathTracker.zLink:IsShown() and BiSPathTracker.zArrow:IsShown(), "opened: its guide and link buttons")
	assert(BP.Tracker.ZoneGuide(zr.up), "Guide in new tab: Polestar's guide for the item, in a tab of its own")
	zr._scripts.OnClick(zr)
	assert(t.zopen == nil, "clicked again: closed")
	BP.Tracker.SetTab("plan")
	assert(not zr:IsShown(), "Plan tab: no zone rows")
	P.Codex.Quest, P.Codex.Npc, P.QuestDB, C_Map.GetBestMapForUnit = oldQ, oldN, oldDB, oldMap
	BP.LastPlan = keepPlan
	BP.Zone.Clear()
	-- Every pick listed: taller than it may grow, so it scrolls.
	t.allNext = true; BP.Tracker.ListMax = 1
	BP.Tracker.Refresh()
	assert(BiSPathTracker._h <= 28 + BP.Tracker.TabsHeight() + BP.Tracker.MaxBody(), "no taller than its limit: " .. tostring(BiSPathTracker._h))
	t.allNext = nil; BP.Tracker.ListMax = nil
end
print("tracker fold ok")

-- In combat: fade or hide as Settings says, back after; time still counts.
do
	BP.Tracker.FADE_TIME = 0 -- no easing: the alpha lands at once
	BP.Tracker.Show()
	S.trackerCombat = "fade"; BP.Tracker._inCombat = true; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:GetAlpha() < 1 and BiSPathTracker:IsShown(), "faded")
	S.trackerCombat = "hide"; BP.Tracker.ApplyCombat()
	assert(not BiSPathTracker:IsShown() and BP.Tracker.Active(), "hidden for the fight, your time still counts")
	BP.Tracker._inCombat = false; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:IsShown() and BiSPathTracker:GetAlpha() == 1, "back after the fight")
	S.trackerCombat = nil

	-- Out of combat: faded until the mouse is over it, to the chosen strength.
	S.trackerIdle = "fade"; S.trackerFadeAlpha = 0.15; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:GetAlpha() == 0.15, "faded out of combat: " .. BiSPathTracker:GetAlpha())
	BiSPathTracker.IsMouseOver = function() return true end
	BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:GetAlpha() == 1, "pointing at it brings it back")
	BiSPathTracker.IsMouseOver = nil
	-- In combat the combat choice rules: Show there means shown.
	BP.Tracker._inCombat = true; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:GetAlpha() == 1, "combat Show overrides the idle fade")
	BP.Tracker._inCombat = false
	-- Inside a raid: the raid choice between pulls, the combat one in a fight.
	local oldInst = IsInInstance
	IsInInstance = function() return true, "raid" end
	S.trackerRaid = "show"; S.trackerCombat = "hide"; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:IsShown() and BiSPathTracker:GetAlpha() == 1, "raid Show between pulls, though combat hides")
	BP.Tracker._inCombat = true; BP.Tracker.ApplyCombat()
	assert(not BiSPathTracker:IsShown(), "a fight in the raid: combat's Hide")
	BP.Tracker._inCombat = false; S.trackerRaid = "fade"; BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:IsShown() and BiSPathTracker:GetAlpha() == 0.15, "raid Fade between pulls")
	IsInInstance = oldInst; S.trackerRaid = nil; S.trackerCombat = nil
	-- Easing: the alpha moves over time, then the fader stops when nothing needs watching.
	BP.Tracker.FADE_TIME = 0.25
	S.trackerIdle = nil; S.trackerFadeAlpha = nil
	BiSPathTracker:SetAlpha(0.3); BP.Tracker.ApplyCombat()
	assert(BiSPathTracker:GetAlpha() == 0.3, "eases, not a jump")
	ENV.drive(BP)
	assert(BiSPathTracker:GetAlpha() == 1, "eased back to full")
	BP.Tracker.FADE_TIME = 0.25
end
print("combat ok")

-- Near the bottom of the screen the tracker opens up; with room below, down.
do
	BP.Tracker.Show()
	local t, oldH = BP.Account().tracker, UIParent.GetHeight
	UIParent.GetHeight = function() return 1000 end
	t.point, t.rel, t.x, t.y = "TOPLEFT", "BOTTOMLEFT", 100, 150
	BP.Tracker.Place(300)
	assert(BP.Tracker.OpensUp, "no room below: opens up")
	t.y = 900; BP.Tracker.Place(300)
	assert(not BP.Tracker.OpensUp, "room below: opens down")
	t.y = 150; BP.Tracker.Place(0)
	assert(not BP.Tracker.OpensUp, "folded: nothing to open")
	-- Swapping Plan (short) and Here (tall) never flips it: by where it is, not what it shows.
	t.y = 420; BP.Tracker.Place(100)
	local first = BP.Tracker.OpensUp
	BP.Tracker.Place(400)
	assert(BP.Tracker.OpensUp == first and first, "short or tall, the same way")
	UIParent.GetHeight = oldH
	BP.Tracker.PinTop()
end
print("open up ok")

-- Secret values (the client hides some answers from add-ons): never tested.
do
	local SECRET = setmetatable({}, { __name = "secret" })
	local oldIs, oldAfk, oldCombat = issecretvalue, UnitIsAFK, UnitAffectingCombat
	issecretvalue = function(v) return v == SECRET end
	UnitIsAFK = function() return SECRET end
	UnitAffectingCombat = function() return SECRET end
	assert(BP.Known(SECRET) == nil and BP.Known(5) == 5 and BP.Known(false) == false, "Known passes plain values only")
	local e = BP.Tracker.Current()
	if e then
		local before = BP.PaceSpent(e.pick.id)
		BP.PaceTick(e, 5)
		assert(BP.PaceSpent(e.pick.id) == before + 5, "a secret AFK flag reads as not AFK")
	end
	assert(BP.Tracker.FadeMode() == (S.trackerIdle or "show"), "a secret combat flag reads as not fighting")
	issecretvalue, UnitIsAFK, UnitAffectingCombat = oldIs, oldAfk, oldCombat
end
print("secrets ok")

-- First run: no plan, the tracker offers Optimize.
do
	local oldPlan = BP.LastPlan
	BP.LastPlan = nil
	BP.Tracker.Refresh()
	assert(BiSPathTracker.start:IsShown() and BiSPathTracker.empty:GetText():find("effort", 1, true), "an Optimize button and a word on effort")
	BP.LastPlan = oldPlan
	BP.Tracker.Refresh()
	assert(not BiSPathTracker.start:IsShown(), "with a plan, gone")
	assert(type(BP.Tracker.GuideCurrent) == "function", "the key binding's Guide me")
end
print("first run ok")
-- The bar folds the tracker; its own button opens the window.
do
	BP.Tracker.Show()
	local t = BP.Account().tracker
	t.collapsed = nil
	BiSPathTracker.bar._scripts.OnClick(BiSPathTracker.bar)
	assert(t.collapsed and not BiSPathTracker.scroll:IsShown(), "a click on the bar folds it")
	BiSPathTracker.bar._scripts.OnClick(BiSPathTracker.bar)
	assert(not t.collapsed and BiSPathTracker.scroll:IsShown(), "and opens it again")
	-- The current pick folds to its name and slot line, and back; kept.
	BP.Tracker.SetTab("plan")
	assert(BiSPathTracker.current, "a current pick to fold")
	do
		assert(BiSPathTracker.go:IsShown() and BiSPathTracker.cardFold:IsShown(), "the pick in full, with its fold")
		BiSPathTracker.cardFold._scripts.OnClick(BiSPathTracker.cardFold)
		assert(t.cardFolded and BiSPathTracker.item:IsShown() and BiSPathTracker.name:IsShown()
			and not BiSPathTracker.go:IsShown() and not BiSPathTracker.now:IsShown() and not BiSPathTracker.src:IsShown(), "folded: name and slot only")
		BiSPathTracker.cardFold._scripts.OnClick(BiSPathTracker.cardFold)
		assert(not t.cardFolded and BiSPathTracker.go:IsShown(), "open again")
	end
	-- A row's tooltip goes beside the tracker, on the side with room, not over the list.
	do
		local tr, owner = BiSPathTracker, {}
		function owner.GetLeft() return 20 end
		function owner.GetRight() return 300 end
		local oldL, oldR, oldW = rawget(tr, "GetLeft"), rawget(tr, "GetRight"), rawget(UIParent, "GetWidth")
		local pts, oldSP, oldOwner = {}, rawget(GameTooltip, "SetPoint"), rawget(GameTooltip, "SetOwner")
		GameTooltip.SetPoint = function(_, ...) pts[#pts + 1] = { ... } end
		GameTooltip.SetOwner = function(_, _, a) pts.anchor = a end
		UIParent.GetWidth = function() return 1920 end
		tr.GetLeft, tr.GetRight = function() return 10 end, function() return 310 end
		BP.Tracker.Tip(owner)
		assert(pts.anchor == "ANCHOR_NONE" and pts[1][1] == "TOPLEFT" and pts[1][3] == "TOPRIGHT" and pts[1][4] == 16, "at the left edge: to its right, past its edge")
		pts = {}
		tr.GetLeft, tr.GetRight = function() return 1600 end, function() return 1900 end
		function owner.GetLeft() return 1610 end
		function owner.GetRight() return 1890 end
		BP.Tracker.Tip(owner)
		assert(pts[1][1] == "TOPRIGHT" and pts[1][3] == "TOPLEFT" and pts[1][4] == -16, "at the right edge: to its left")
		tr.GetLeft, tr.GetRight, UIParent.GetWidth = oldL, oldR, oldW
		GameTooltip.SetPoint, GameTooltip.SetOwner = oldSP, oldOwner
	end
	BiSPathFrame:Hide()
	BiSPathTracker.openApp._scripts.OnClick(BiSPathTracker.openApp)
	assert(BiSPathFrame:IsShown(), "the window button opens BiS Path")
end
print("tracker bar ok")
-- Reputation gates and honest chain time.
do
	local G = BP.RepGates
	local Q = Polestar.Codex.Quest
	local L = Polestar.Lookup
	local savedQuest, savedChain, savedEnd, savedItem, savedNpc = Q, L.QuestChain, L.QuestEnd, Polestar.Codex.Item, Polestar.Codex.Npc
	local oldInfo = GetFactionInfoByID
	-- Hostile 2575/3000 with Timbermaw Hold: 3,425 to Neutral.
	GetFactionInfoByID = function(id) if id == 576 then return "Timbermaw Hold", "", 2, -6000, -3000, -3425 end end
	assert(G.Gap(576, 4) == 3425, "the real gap, not whole standings")
	assert(G.Seconds(3425) == math.floor(3425 / G.REP_PER_HOUR * 3600 + 0.5), "time at the rate")
	assert(G.NeedText({ faction = 576, name = "Timbermaw Hold", standing = 4 }):find("3,425 reputation to go", 1, true), "the gap in words")
	-- A faction the client tells nothing about: its known start.
	GetFactionInfoByID = function() return nil end
	assert(G.Gap(576, 4) == 3500, "Timbermaw starts at Hostile 2500")
	GetFactionInfoByID = function(id) if id == 576 then return "Timbermaw Hold", "", 2, -6000, -3000, -3425 end end
	BP.ClearChainCache()

	-- Report to Rageroar: taken from Ekkal (friendly), handed in at Ursolan.
	local qs = {
		[86746] = { id = 86746, title = "The Legashi Threat", start = { npc = { 235903 } }, ["end"] = { npc = { 235903 } }, objectives = {} },
		[86752] = { id = 86752, title = "Report to Rageroar", start = { npc = { 235903 } }, ["end"] = { npc = { 236573 } }, objectives = {} },
		[600] = { id = 600, title = "Drops", start = { npc = { 950 } }, ["end"] = { npc = { 950 } }, objectives = { { type = "item", id = 3001, count = 5 } } },
		[601] = { id = 601, title = "A snapshot", start = { npc = { 950 } }, ["end"] = { npc = { 950 } }, objectives = { { type = "item", id = 3002, count = 1 } } },
		[602] = { id = 602, title = "Far away", start = { npc = { 951 } }, ["end"] = { npc = { 952 } }, objectives = {} },
		[603] = { id = 603, title = "Their errand", start = { npc = { 953 } }, ["end"] = { npc = { 953 } }, objectives = {} },
	}
	Polestar.Codex.Quest = function(id) return qs[id] or Q(id) end
	Polestar.Codex.Item = function(id)
		if id == 3001 then return { sources = { { type = "drop", npc = 960, chance = 25 } } } end
		if id == 3002 then return { sources = {} } end
		return savedItem(id)
	end
	Polestar.Codex.Npc = function(id)
		if id == 235903 then return { faction = "AH" } end
		if id == 236573 then return {} end
		if id == 960 then return { level = 50 } end
		return savedNpc(id)
	end
	L.QuestChain = function(q)
		if q == 86752 then return { qs[86746], qs[86752] } end
		return { qs[q] or Q(q) }
	end
	local t, needs, flags = BP.ChainSeconds(86752)
	assert(needs and #needs == 1 and needs[1].faction == 576 and needs[1].standing == 4 and needs[1].points == 3425,
		"the Blackmaw turn-in wants Neutral with Timbermaw Hold")
	assert(t >= G.Seconds(3425), "and its grind is in the chain's time")
	assert(flags.quests == 2, "two quests in the chain")
	assert(G.QuestBlocked(qs[86752]):find("Neutral", 1, true), "the zone list knows it's blocked")
	assert(G.QuestBlocked(qs[86746]) == nil, "Ekkal's own quest isn't")
	-- Neutral reached: no gate.
	GetFactionInfoByID = function(id) if id == 576 then return "Timbermaw Hold", "", 4, 0, 3000, 10 end end
	BP.ClearChainCache()
	local _, needs2 = BP.ChainSeconds(86752)
	assert(not needs2, "at Neutral nothing to climb")
	GetFactionInfoByID = function(id) if id == 576 then return "Timbermaw Hold", "", 2, -6000, -3000, -3425 end end

	-- Items by their drop chance; an item no data places is a rough guess.
	BP.ClearChainCache()
	local tDrop = BP.ChainSeconds(600)
	assert(tDrop >= 5 * 40 * 4, "five items at 25%: twenty kills")
	local _, _, f601 = BP.ChainSeconds(601)
	assert(f601.rough == "A snapshot", "unplaced item: rough")

	-- Travel between giver and turn-in, held to what flights make of it.
	L.QuestEnd = function(ends)
		local id = ends and ends.npc and ends.npc[1]
		if id == 952 then return { name = "Far", spawn = { map = 1446, x = 50, y = 50 } } end
		return { name = "Here", spawn = { map = 1444, x = 50, y = 50 } }
	end
	local oldTravel, oldCompat = L.Travel, Polestar.Compat.MapToWorld
	L.Travel = function() return 5000 end
	Polestar.Compat.MapToWorld = function() return 1, 0, 0 end
	BP.ClearChainCache()
	local tFar = BP.ChainSeconds(602)
	assert(tFar >= 300 + 900 and tFar < 300 + 5000, "a long leg counts, capped")

	-- Learning: a pick's quest NPC found hostile takes its chain out.
	local oldGUID, oldReaction, oldName = UnitGUID, UnitReaction, UnitName
	UnitGUID = function() return "Creature-0-1-2-3-953-0000" end
	UnitReaction = function() return 2 end
	UnitName = function() return "Grumpy" end
	G.Watch[953] = true
	BP.Settings().hostileNpcs = nil
	G.Check("target")
	assert(BP.Settings().hostileNpcs[953], "learned: hostile")
	assert(G.QuestBlocked(qs[603]):find("Grumpy is hostile", 1, true), "its quest is blocked")
	BP.ClearChainCache()
	local _, _, f603 = BP.ChainSeconds(603)
	assert(f603.hostile == "Grumpy", "the chain knows")
	UnitReaction = function() return 4 end
	G.Check("target")
	assert(not BP.Settings().hostileNpcs[953], "friendly again: forgotten")
	UnitGUID, UnitReaction, UnitName = oldGUID, oldReaction, oldName

	-- The source line says the reward is the last of the chain.
	local K = BP.UIKit
	local text = K.sourceText({ kind = "quests", chainQuests = 7, row = { type = "quest", label = "The Morrow Stone", zone = "Feralas" } })
	assert(text:find("The Morrow Stone", 1, true) and text:find("7 steps", 1, true), "the chain's length on the source line: " .. text)
	local rough = K.sourceText({ kind = "quests", rough = "A snapshot", row = { type = "quest", label = "X" } })
	assert(rough:find("rough estimate", 1, true), "a rough estimate says so")

	-- Each faction at its own pace: the Argent Dawn from Neutral 0.
	local oldTarget = BP.TargetLevel
	GetFactionInfoByID = function(id) if id == 529 then return "Argent Dawn", "", 4, 0, 3000, 0 end end
	BP.TargetLevel = function() return 58 end
	assert(G.Seconds(3000, 529) == 4 * 3600, "Friendly at 750 an hour, at 58")
	-- Friendly to Revered: 6,000 at 750, then 12,000 at 350 (kills stop at Honored).
	assert(G.Seconds(18000, 529, 3000) == math.floor(6000 / 750 * 3600 + 12000 / 350 * 3600 + 0.5), "slower past Honored")
	-- Below level 55 the Plaguelands are above you: 40% of the rate.
	BP.TargetLevel = function() return 52 end
	assert(G.Seconds(3000, 529) == 10 * 3600, "at 52: ten hours, not four")
	assert(G.Need(529, 5).seconds == 10 * 3600, "the need counts it")
	assert(G.RateText(529, 4):find("about 300 reputation an hour (its content starts near level 55)", 1, true), "the rate in words")
	-- A faction with no rate of its own: the general one.
	assert(G.Seconds(1500, 47) == 2 * 3600, "general rate")
	BP.TargetLevel = oldTarget

	L.Travel, Polestar.Compat.MapToWorld = oldTravel, oldCompat
	Polestar.Codex.Quest, L.QuestChain, L.QuestEnd, Polestar.Codex.Item, Polestar.Codex.Npc = savedQuest, savedChain, savedEnd, savedItem, savedNpc
	GetFactionInfoByID = oldInfo
	BP.ClearChainCache()
end
print("rep gates ok")

-- Quest rows name who to see next, and Alt-click points the arrow there.
do
	local L, C = Polestar.Lookup, Polestar.Codex
	local oldChain, oldEnd, oldQuest, oldOn = L.ChainProgress, L.QuestEnd, C.Quest, Polestar.Compat.IsOnQuest
	local oldMap, oldAlt = C_Map.GetMapInfo, IsAltKeyDown
	C.Quest = function(id) return { id = id, title = "Quest " .. id, start = { npc = { 7 } }, ["end"] = { npc = { 8 } } } end
	L.QuestEnd = function(ends) local id = ends.npc[1]; return { name = id == 7 and "Duthorian Rall" or "Hand-in Harry", spawn = { map = 1453, x = 0.5, y = 0.4 } } end
	C_Map.GetMapInfo = function() return { name = "Stormwind City" } end
	Polestar.Compat.IsOnQuest = function() return false end
	local K = BP.UIKit
	-- A quest on its own: its giver and where.
	L.ChainProgress = function() return nil end
	local row = { type = "quest", label = "The Tome of Divinity", src = { quest = 500 } }
	local text = K.sourceText({ kind = "quests", row = row })
	assert(text:find("from ", 1, true) and text:find("Duthorian Rall", 1, true) and text:find("Stormwind City", 1, true), "the giver and the zone: " .. text)
	-- In your log: the hand-in.
	Polestar.Compat.IsOnQuest = function() return true end
	text = K.sourceText({ kind = "quests", row = row })
	assert(text:find("hand in to ", 1, true) and text:find("Hand-in Harry", 1, true), "the hand-in once taken")
	Polestar.Compat.IsOnQuest = function() return false end
	-- A chain partway: the next quest's giver.
	L.ChainProgress = function() return { quests = { { id = 1, title = "First", state = "done" }, { id = 2, title = "Second", state = "open" }, { id = 500, title = "Reward", state = "later" } }, step = 2, total = 3 } end
	text = K.sourceText({ kind = "quests", chainQuests = 3, row = row })
	assert(text:find("step 2 of 3", 1, true) and text:find("Duthorian Rall", 1, true), "the chain's next giver")
	assert(BP.QuestStop(row).title == "Second", "the step's quest")
	assert(BP.NextPlaceText({ pick = { id = 1 }, src = { row = row } }):find("Duthorian Rall (Second), Stormwind City", 1, true), "Show the way says where")
	assert(BP.NextPlaceText({ pick = { id = 1 }, src = { row = { type = "drop" } } }) == nil, "nowhere: no button")
	-- A quest that starts from a dropped item: the item and who drops it.
	L.ChainProgress = function() return nil end
	local oldItem, oldCount = C.Item, Polestar.Compat.GetItemCount
	C.Quest = function(id) return { id = id, title = "The Fall of Ossirian", start = { item = { 21220 } }, ["end"] = { npc = { 8 } } } end
	C.Item = function() return { sources = { { type = "drop", npc = 15339, chance = 100 } } } end
	Polestar.Compat.GetItemCount = function() return 0 end
	L.QuestEnd = function(ends) return ends.npc[1] == 15339 and { name = "Ossirian the Unscarred", spawn = { map = 717, x = 0.5, y = 0.5 } } or nil end
	text = K.sourceText({ kind = "quests", row = row })
	assert(text:find("starts from ", 1, true) and text:find("dropped by ", 1, true) and text:find("Ossirian the Unscarred", 1, true), "item start: " .. text)
	Polestar.Compat.GetItemCount = function() return 1 end
	text = K.sourceText({ kind = "quests", row = row })
	assert(text:find("you have it", 1, true), "the item in your bags: " .. text)
	assert(BP.NextPlaceText({ pick = { id = 1 }, src = { row = row } }) == nil, "in your bags: nowhere to go")
	C.Item, Polestar.Compat.GetItemCount = oldItem, oldCount
	C.Quest = function(id) return { id = id, title = "Quest " .. id, start = { npc = { 7 } }, ["end"] = { npc = { 8 } } } end
	L.QuestEnd = function(ends) local id = ends.npc[1]; return { name = id == 7 and "Duthorian Rall" or "Hand-in Harry", spawn = { map = 1453, x = 0.5, y = 0.4 } } end
	L.ChainProgress = function() return { quests = { { id = 1, title = "First", state = "done" }, { id = 2, title = "Second", state = "open" }, { id = 500, title = "Reward", state = "later" } }, step = 2, total = 3 } end
	-- Alt-click: the arrow to that giver.
	local went
	local oldNav = Polestar.Nav.API.Navigate
	Polestar.Nav.API.Navigate = function(owner, map, x, y, title) went = { map = map, title = title } return true end
	assert(BP.GoTo({ pick = { id = 1 }, src = { row = row } }), "pointed")
	assert(went and went.map == 1453 and went.title:find("Duthorian Rall (Second)", 1, true), "to the next giver")
	Polestar.Nav.API.Navigate = oldNav
	L.ChainProgress, L.QuestEnd, C.Quest, Polestar.Compat.IsOnQuest = oldChain, oldEnd, oldQuest, oldOn
	C_Map.GetMapInfo, IsAltKeyDown = oldMap, oldAlt
end
print("quest stops ok")
do
	local C = Polestar.Codex
	local oldNpc = C.Npc
	C.Npc = function(id) return id == 11536 and { name = "Quartermaster Miranda Breechlock" } or nil end
	local text = BP.UIKit.sourceText({ kind = "vendors", row = { type = "rep", label = "Argent Dawn", standing = 6, zone = "Eastern Plaguelands", src = { npc = 11536 } } })
	assert(text:find("Honored", 1, true) and text:find("Quartermaster Miranda Breechlock", 1, true) and text:find("Eastern Plaguelands", 1, true), "rep vendor: " .. text)
	C.Npc = oldNpc
end
print("rep vendors ok")
do
	local C, L = Polestar.Codex, Polestar.Lookup
	local oldItem, oldNpc, oldEnd, oldMap = C.Item, C.Npc, L.QuestEnd, C_Map.GetMapInfo
	C.Item = function() return { sources = { { type = "drop", npc = 7271, chance = 20 }, { type = "drop", npc = 1, chance = 1 } } } end
	C.Npc = function(id) return { name = id == 7271 and "Nekrum Gutchewer" or "Someone" } end
	L.QuestEnd = function() return { name = "x", spawn = { map = 1176 } } end
	C_Map.GetMapInfo = function() return { name = "Zul'Farrak" } end
	local t = BP.DropText(9240)
	assert(t:find("from Nekrum Gutchewer, Zul'Farrak", 1, true), "the likeliest dropper: " .. t)
	C.Item = function() return { sources = { { type = "vendor", npc = 5 } } } end
	assert(BP.DropText(1) == "", "nothing drops it")
	C.Item, C.Npc, L.QuestEnd, C_Map.GetMapInfo = oldItem, oldNpc, oldEnd, oldMap
end
print("drop text ok")
-- A chain reads as steps: how far along, how many to go, where each happens.
do
	local L, C = Polestar.Lookup, Polestar.Codex
	local oldChain, oldEnd, oldQuest, oldMap = L.ChainProgress, L.QuestEnd, C.Quest, C_Map.GetMapInfo
	C.Quest = function(id) return { id = id, title = "Quest " .. id, start = { npc = { id } }, ["end"] = { npc = { id } } } end
	L.QuestEnd = function(ends) return { name = "Giver " .. ends.npc[1], spawn = { map = 1, x = 0.5, y = 0.5 } } end
	C_Map.GetMapInfo = function() return { name = "Blasted Lands" } end
	L.ChainProgress = function() return { quests = {
		{ id = 1, title = "Witherbark Cages", state = "done" },
		{ id = 2, title = "The Altar of Zul", state = "done" },
		{ id = 3, title = "Nekrum's Medallion", state = "open" },
		{ id = 4, title = "The Divination", state = "later", why = "After an earlier quest" },
		{ id = 9, title = "Saving Sharpbeak", state = "later", why = "Requires level 50" },
	}, step = 3, total = 5 } end
	local chain = BP.ChainSteps(9, true)
	assert(chain.total == 5 and chain.done == 2 and chain.toGo == 3 and chain.step == 3, "counts")
	assert(chain.steps[3].next and chain.steps[5].reward, "next and reward marked")
	assert(chain.steps[4].why == nil and chain.steps[5].why == "Requires level 50", "only reasons beyond the order")
	assert(chain.steps[1].stop == nil and chain.steps[3].stop.name == "Giver 3", "places only for quests to do")
	local row = { type = "quest", label = "Saving Sharpbeak", src = { quest = 9 } }
	local text = BP.UIKit.sourceText({ kind = "quests", row = row })
	assert(text:find("step 3 of 5", 1, true) and text:find("Giver 3", 1, true), "the row: " .. text)
	local function joined(lines) local t = {} for _, l in ipairs(lines) do t[#t + 1] = l.text end return table.concat(t, "\n") end
	local all = joined(BP.ChainLines(chain, 1, "all"))
	assert(all:find("2 OF 5 DONE", 1, true) and all:find("3 TO GO", 1, true), "header: " .. all)
	assert(all:find("3. Nekrum's Medallion", 1, true) and all:find("next", 1, true), "numbered, next marked")
	assert(all:find("from ", 1, true) and all:find("Giver 4", 1, true), "where for later steps")
	assert(all:find("Requires level 50", 1, true), "the level")
	local tracker = joined(BP.ChainLines(chain, 1, "next"))
	assert(tracker:find("Giver 3", 1, true) and not tracker:find("Giver 4", 1, true), "the tracker: only the next step's place")
	-- Not started: its length.
	L.ChainProgress = function() return { quests = { { id = 1, title = "A", state = "open" }, { id = 9, title = "B", state = "later", why = "After an earlier quest" } }, step = 1, total = 2 } end
	text = BP.UIKit.sourceText({ kind = "quests", row = row })
	assert(text:find("2 steps", 1, true), "not started: " .. text)
	L.ChainProgress, L.QuestEnd, C.Quest, C_Map.GetMapInfo = oldChain, oldEnd, oldQuest, oldMap
end
print("chain steps ok")
-- A quest-start item's tooltip names the pick it leads to.
do
	local L, C = Polestar.Lookup, Polestar.Codex
	local oldChain, oldQuest, oldPlan = L.ChainProgress, C.Quest, BP.LastPlan
	L.ChainProgress = function() return nil end
	C.Quest = function(id) return { id = id, title = "The Fall of Ossirian", start = { item = { 21220 } } } end
	BP.LastPlan = { slots = { { slot = { label = "Neck" }, pick = { id = 21507 }, src = { row = { type = "quest", src = { quest = 8791 } } } } } }
	local line = BP.StartItemLine(21220)
	assert(line and line:find("The Fall of Ossirian", 1, true) and line:find("your Neck pick", 1, true), "start item: " .. tostring(line))
	assert(BP.StartItemLine(1) == nil, "other items: nothing")
	L.ChainProgress, C.Quest, BP.LastPlan = oldChain, oldQuest, oldPlan
end
print("start items ok")
-- Bug hunt: a finished quest has no next stop, an other-faction giver says
-- so, and the start-item index waits for the Codex.
do
	local L, C, K = Polestar.Lookup, Polestar.Codex, Polestar.Compat
	local oldChain, oldEnd, oldQuest, oldDone, oldPlan = L.ChainProgress, L.QuestEnd, C.Quest, K.IsQuestCompleted, BP.LastPlan
	C.Quest = function(id) return { id = id, title = "Q" .. id, start = { npc = { 7 } }, ["end"] = { npc = { 7 } } } end
	L.QuestEnd = function() return { name = "Gruk", hostile = true, faction = "H", spawn = { map = 1, x = 0.1, y = 0.1 } } end
	L.ChainProgress = function() return nil end
	K.IsQuestCompleted = function() return false end
	local row = { type = "quest", label = "Q5", src = { quest = 5 } }
	local text = BP.UIKit.sourceText({ kind = "quests", row = row })
	assert(text:find("Gruk", 1, true) and text:find("other faction", 1, true), "other faction: " .. text)
	K.IsQuestCompleted = function() return true end
	assert(BP.QuestStop(row) == nil, "done: nowhere to go")
	K.IsQuestCompleted = function() return false end
	L.ChainProgress = function() return { quests = { { id = 1, title = "A", state = "done" }, { id = 5, title = "B", state = "done" } }, step = 2, total = 2, done = true } end
	assert(BP.QuestStop(row) == nil, "chain done: nowhere to go")
	text = BP.UIKit.sourceText({ kind = "quests", row = row })
	assert(text:find("all 2 done", 1, true), "chain done: " .. text)
	-- Places for the tracker: only the next quest's.
	L.ChainProgress = function() return { quests = { { id = 1, title = "A", state = "open" }, { id = 5, title = "B", state = "later" } }, step = 1, total = 2 } end
	local chain = BP.ChainSteps(5, "next")
	assert(chain.steps[1].stop and not chain.steps[2].stop, "only the next")
	-- No Codex yet: no line, and nothing cached.
	C.Quest = nil
	BP.LastPlan = { slots = { { slot = { label = "Neck" }, pick = { id = 21507 }, src = { row = { type = "quest", src = { quest = 8791 } } } } } }
	assert(BP.StartItemLine(21220) == nil, "no Codex: nothing")
	L.ChainProgress = function() return nil end
	C.Quest = function(id) return { id = id, title = "The Fall of Ossirian", start = { item = { 21220 } } } end
	assert(BP.StartItemLine(21220), "the Codex loaded: found on the next hover")
	L.ChainProgress, L.QuestEnd, C.Quest, K.IsQuestCompleted, BP.LastPlan = oldChain, oldEnd, oldQuest, oldDone, oldPlan
end
print("bug hunt ok")
-- Reputation to earn: one line per faction, shared by the picks it unlocks.
do
	local G = BP.RepGates
	local oldValue, oldNeed, oldOf = G.Value, G.Need, G.StandingOf
	G.Value = function(f) return f == 529 and 2250 or 0 end
	G.Need = function(f, st) return { faction = f, standing = st, seconds = f == 529 and 12 * 3600 or 55 * 3600 } end
	G.StandingOf = function() return 4 end
	local ad = { faction = 529, name = "Argent Dawn", standing = 6, seconds = 1 }
	local p = { slots = {
		{ slot = { label = "Head" }, pick = { id = 1 }, src = { repNeeds = { ad } } },
		{ slot = { label = "Chest" }, pick = { id = 2 }, src = { repNeeds = { ad } } },
		{ slot = { label = "Feet" }, pick = { id = 3 }, src = { repNeeds = { { faction = 529, name = "Argent Dawn", standing = 5 } } } },
		{ slot = { label = "Wrist" }, pick = { id = 4 }, src = { repNeeds = { { faction = 609, name = "Cenarion Circle", standing = 7 } } } },
		{ slot = { label = "Neck" }, pick = { id = 5 }, have = true, src = { repNeeds = { ad } } },
	} }
	local reps = BP.RepSummary(p)
	assert(#reps == 2 and reps[1].name == "Argent Dawn" and #reps[1].picks == 3, "one line per faction, most picks first")
	assert(reps[1].standing == 6 and reps[1].seconds == 12 * 3600, "the highest standing, its time once")
	assert(reps[2].name == "Cenarion Circle" and #reps[2].picks == 1, "the other faction")
	local frac, value, target = BP.RepFraction(529, 6)
	assert(math.abs(frac - 0.25) < 1e-6 and value == 2250 and target == 9000, "a quarter of the way to Honored")
	local f2, color = BP.PickProgress(p.slots[1])
	assert(math.abs(f2 - 0.25) < 1e-6 and color == "warning", "the row's bar: reputation")
	assert(BP.PickProgress({ pick = { id = 9 }, src = { row = { type = "drop" } } }) == nil, "nothing to show")
	-- Drawn above the plan's rows.
	local lp = BP.LastPlan
	local target
	for _, e in ipairs(lp and lp.slots or {}) do if e.pick and e.src and not e.have and not e.small then target = e; break end end
	if target then
		local saved = target.src.repNeeds
		target.src.repNeeds = { ad }
		BP.Toggle("plan")
		BP.RefreshPlanView()
		local function adLine()
			for _, l in ipairs(BP.UI_RepLines()) do if l:IsShown() and l.rep and l.rep.name == "Argent Dawn" then return l end end
		end
		assert(adLine(), "the strip is drawn")
		target.src.repNeeds = saved
		BP.RefreshPlanView()
		assert(not adLine(), "gone with the need")
	end
	G.Value, G.Need, G.StandingOf = oldValue, oldNeed, oldOf
end
print("rep strip ok")
-- Gains measured against another spec's gear say so.
do
	local oldLines = BP.SpecLines
	BP.SpecLines = function() return { { index = 1, label = "|Ticon:12|t Shadow", spec = "Shadow", compare = "worn" }, { index = 2, label = "Holy", spec = "Holy", compare = "bags" } } end
	local function planWith(pcts, mode)
		local p = { specMode = mode, slots = {} }
		for i, v in ipairs(pcts) do p.slots[i] = { pick = { id = i }, gainPct = v } end
		return p
	end
	local warn, name = BP.WrongGearWarning(planWith({ 253, 144, 190, 33, 231, 176, 214, 229, 327 }))
	assert(warn and name == "Shadow" and warn:find("+214%", 1, true), "high gains, compared with what you wear: " .. tostring(warn))
	assert(BP.WrongGearWarning(planWith({ 60, 40, 92, 33, 51 })) == nil, "ordinary gains: nothing")
	assert(BP.WrongGearWarning(planWith({ 253, 300, 190, 231, 214 }, "line:2")) == nil, "Holy compares with your bags: nothing")
	assert(BP.WrongGearWarning(planWith({ 253, 300 })) == nil, "too few picks to judge")
	assert(BP.CompareText("bags") == "the best you carry" and BP.CompareText(nil) == "what you wear", "compare in words")
	BP.SpecLines = oldLines
end
print("wrong gear ok")
-- Every spec of your class: FLBiS lines exact, the rest by weights alone;
-- Two sets plans both and switches between them.
do
	local FLB = ForeverLevelingBiS_API
	local S = BP.Settings()
	local oldSpecs, oldMode, oldB, oldActive, oldPlan = FLB.GetSpecs, S.specMode, S.setB, S.activeSet, BP.LastPlan
	FLB.GetSpecs = function() return { "holy", "shadow", "discipline" } end
	local all = BP.AllSpecs()
	-- Active (follows your talents), each FLBiS line pinned by name, then the rest.
	assert(#all == 4 and all[1].key == "main" and all[1].follows and all[2].key == "pin:holy" and all[3].key == "pin:shadow"
		and all[4].key == "spec:discipline" and all[4].weightsOnly, "active, lines pinned, then the rest")
	assert(BP.DefaultSetB() == "pin:shadow", "the second set: the first spec that isn't the active one")
	-- A pin follows its spec's line wherever FLBiS puts it (it moves to the
	-- front on a talent swap), and a spec with no line falls back to its weights.
	assert(BP.ResolvePin("pin:shadow") == "line:2" and BP.ResolvePin("pin:holy") == "main", "pinned by name")
	assert(BP.ResolvePin("pin:discipline") == "spec:discipline", "no line: its weights")
	local oldLines = BP.SpecLines
	BP.SpecLines = function() return { { index = 1, spec = "Shadow", label = "Shadow" }, { index = 2, spec = "Holy", label = "Holy" } } end
	assert(BP.ResolvePin("pin:holy") == "line:2", "talents swapped: Holy is the second line now, still planned")
	BP.SpecLines = oldLines
	-- A spec not set up in FLBiS plans by its weights.
	S.specMode = "spec:discipline"
	local p = ENV.drive(BP)
	assert(p and p.specMode == "spec:discipline" and p.lines[1].weightsOnly, "weights-only plan")
	local picks = 0
	for _, e in ipairs(p.slots) do if e.pick then picks = picks + 1 end end
	assert(picks > 0, "it picks gear")
	-- Two sets: holy (main) and discipline.
	S.specMode, S.setB, S.activeSet = "sets", "spec:discipline", 1
	assert(BP.EffectiveSpecMode() == "main", "set 1: the main line")
	S.activeSet = 2
	assert(BP.EffectiveSpecMode() == "spec:discipline", "set 2: its spec")
	S.activeSet = 1
	ENV.drive(BP)
	assert(BP.SetPlans and BP.SetPlans[1] and BP.SetPlans[2], "both sets planned")
	assert(BP.SetPlans[1].specMode == "main" and BP.SetPlans[2].specMode == "spec:discipline", "each with its spec")
	assert(BP.LastPlan == BP.SetPlans[1] and S.activeSet == 1, "back on the set you were on")
	local names = BP.SetNames()
	assert(names[1] == "Holy" and names[2] == "Discipline", "set names: " .. tostring(names[1]) .. ", " .. tostring(names[2]))
	assert(BP.OtherSetIds(), "the other set's picks, for 'both sets'")
	BP.ShowSet(2)
	assert(BP.LastPlan == BP.SetPlans[2] and S.activeSet == 2, "switched to the second set")
	-- Kept through a reload.
	local again = BP.RestoreSetPlans()
	assert(again and again[1] and again[2], "both sets saved")
	FLB.GetSpecs = oldSpecs
	S.specMode, S.setB, S.activeSet = oldMode, oldB, oldActive
	BP.SetPlans = nil; S.setPlans = nil
	BP.LastPlan = oldPlan
end
print("specs and sets ok")
-- The Auction House's leveling cost: the price less what a vendor pays back.
do
	local AHm = BP.AH
	local oldInfo, oldGlobal = C_Item.GetItemInfo, GetItemInfo
	local fake = function(id) if id == 7 then return "Pants", nil, 2, 30, 25, "Armor", "Cloth", 1, "INVTYPE_LEGS", 1, 9800 end end
	C_Item.GetItemInfo, GetItemInfo = fake, fake
	local net, sell = AHm.LevelingCost(10000, 7)
	assert(net == 200 and sell == 9800, "1g less 98s: 2s")
	assert(AHm.LevelingCost(5000, 7) == 0, "a vendor pays more than the price: free")
	assert(AHm.LevelingCost(10000, 8) == nil, "unknown vendor price: nil until it loads")
	C_Item.GetItemInfo, GetItemInfo = oldInfo, oldGlobal
end
print("leveling cost ok")
-- Target presets: My level, +5 levels, Pre-raid 60, Raid BiS 60, or a level of your own.
do
	local S = BP.Settings()
	local oldMode, oldTarget, oldEffort, oldRaids = S.targetMode, S.target, S.effort, S.content.raids
	local lvl = UnitLevel("player")
	BP.SetTarget("now")
	assert(BP.TargetLevel() == lvl and BP.TargetMode() == "now", "my level")
	BP.SetTarget("next5")
	assert(BP.TargetLevel() == math.min(60, lvl + 5), "five levels on")
	BP.SetTarget("bis")
	assert(BP.TargetLevel() == 60 and S.content.raids == true and S.effort == "high", "Raid BiS: 60, raids, High")
	BP.SetTarget("prebis")
	assert(BP.TargetLevel() == 60 and S.content.raids == false, "Pre-raid: 60, no raids")
	BP.SetTargetLevel(42)
	assert(BP.TargetLevel() == 42 and BP.TargetMode() == "custom", "a level of your own")
	S.targetMode, S.target = nil, 60
	assert(BP.TargetMode() == "prebis", "an old Pre-BiS 60 setting reads as Pre-raid")
	S.targetMode, S.target, S.effort, S.content.raids = oldMode, oldTarget, oldEffort, oldRaids
end
print("targets ok")
do
	local p = { slots = { { pick = { id = 1 }, src = { weeks = 7 } }, { pick = { id = 2 }, src = { weeks = 10 } }, { pick = { id = 3 }, src = {} } } }
	assert(BP.RaidWeeksText(p):find("2 raid drops (luck)", 1, true), "raid drops: luck, not weeks")
	assert(BP.LuckText({ weeks = 30, guessChance = true }) == "raid drop · chance unknown", "no chance known: said so")
	assert(BP.LuckText({ weeks = 9, dropPct = 12 }) == "raid drop · 12% a kill", "a known chance")
	assert(BP.LuckText({ weeks = 90, dropPct = 3.5 }) == "raid drop · 3.5% a kill", "a small chance")
	assert(BP.LuckText({ seconds = 60 }) == nil, "not a raid drop: nil")
	local ll = BP.LuckLines({ weeks = 30, guessChance = true })
	assert(ll and ll[1]:find("DKP", 1, true) and ll[2]:find("first run", 1, true) and ll[2]:find("30", 1, true), "the tooltip: luck, the share, the average")
	assert(BP.RaidWeeksText({ slots = { { pick = { id = 3 }, src = {} } } }) == "", "no raids: nothing")
end
print("raid weeks ok")
-- Auction House: upgrades from what's listed now.
do
	local function fire(event, ...)
		for _, f in ipairs(frames) do
			local h = f._scripts.OnEvent
			if h then h(f, event, ...) end
		end
	end
	local FLB = ForeverLevelingBiS_API
	local oldGain, oldScore, oldLevel = FLB.GetGain, FLB.ScoreItem, UnitLevel
	local function idOf(link) return tonumber(tostring(link):match("item:(%d+)")) or link end
	-- Gains by item: the ring 1005 is worse than what you wear.
	local GAIN = { [1001] = 10, [1004] = 4, [1006] = 20, [1013] = 2, [1005] = -1 }
	FLB.GetGain = function(link) return GAIN[idOf(link)] or 0 end
	FLB.ScoreItem = function(link) return (GAIN[idOf(link)] or 0) + 20 end
	UnitLevel = function() return 50 end
	local browse, sent, bids, searches = {}, {}, {}, {}
	local ready = true
	C_AuctionHouse = {
		IsThrottledMessageSystemReady = function() return ready end,
		SendBrowseQuery = function(q) sent[#sent + 1] = q end,
		GetBrowseResults = function() return browse end,
		HasFullBrowseResults = function() return true end,
		RequestMoreBrowseResults = function() end,
		SendSearchQuery = function(k) searches[#searches + 1] = k end,
		GetNumItemSearchResults = function() return 2 end,
		GetItemSearchResultInfo = function(_, i)
			return ({ { auctionID = 77, buyoutAmount = 30000, itemLink = "item:1006" }, { auctionID = 78, buyoutAmount = 90000 } })[i]
		end,
		PlaceBid = function(id, amount) bids[#bids + 1] = { id, amount } end,
	}
	local function listing(id, price, suffix) return { itemKey = { itemID = id, itemLevel = 50, itemSuffix = suffix or 0 }, minPrice = price, totalQuantity = 1 } end
	local AH = BP.AH
	assert(not BP.Account().ahPanel or BP.Account().ahPanel.nextLevels == nil, "your level by default")
	BP.Account().ahPanel = { nextLevels = true } -- the next five levels chosen
	fire("AUCTION_HOUSE_SHOW")
	assert(not (BiSPathAuction and BiSPathAuction:IsShown()), "the window doesn't open over the Auction House unasked")
	assert(AH.Opener and AH.Opener:IsShown(), "a BiS Path button by it instead")
	AH.Opener._scripts.OnClick(AH.Opener)
	assert(BiSPathAuction and BiSPathAuction:IsShown() and not AH.Opener:IsShown(), "the button opens the window")
	BiSPathAuction:Hide(); BiSPathAuction._scripts.OnHide(BiSPathAuction)
	assert(AH.Opener:IsShown(), "closed: the button again")
	-- Chosen to open by itself: the window with the Auction House.
	BP.Settings().ahPanel = "auto"
	fire("AUCTION_HOUSE_CLOSED"); fire("AUCTION_HOUSE_SHOW")
	assert(BiSPathAuction:IsShown() and not AH.Opener:IsShown(), "opens by itself, when chosen")
	BP.Settings().ahPanel = nil
	-- The throttle: nothing goes out until the server is ready.
	ready = false
	assert(AH.Scan(), "a search starts")
	assert(#sent == 0, "held for the throttle")
	ready = true
	browse = { listing(1001, 50000), listing(1004, 20000), listing(1006, 400000), listing(1005, 1000), listing(1003, 100), listing(1013, 5000, 0) }
	fire("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
	assert(#sent == 1 and sent[1].maxLevel == 50 and sent[1].itemClassFilters, "your level's weapons and armor")
	assert(#(sent[1].filters or {}) == 0, "no usable-only filter: Forever answers it with nothing")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(#sent == 2 and sent[2].minLevel == 51 and sent[2].maxLevel == 55, "then the next five levels")
	browse = {}
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local r = AH.state.results
	local ids = {}
	for i, l in ipairs(r) do ids[i] = l.id end
	assert(#r == 4, "four upgrades (not the worse ring, not leather): " .. table.concat(ids, ","))
	assert(AH.state.sort == "value" and r[1].id == 1013 and r[#r].id == 1006, "best value first, by default")
	AH.state.sort = "pct"; AH.Rebuild()
	assert(AH.state.results[1].id == 1006, "by upgrade: the staff first")
	AH.state.sort = "price"; AH.Rebuild()
	assert(AH.state.results[1].id == 1013, "by price: the cheapest first")
	AH.state.sort = "priceHigh"; AH.Rebuild()
	assert(AH.state.results[#AH.state.results].id == 1013 and AH.state.results[1].price >= AH.state.results[2].price, "by price, high: the dearest first")
	AH.state.sort = "value"; AH.Rebuild()
	-- A requirement Polestar doesn't hold (a profession here), red in the
	-- game's tooltip: the item goes. A red level line on gear for the next
	-- levels doesn't count.
	do
		local oldTT = C_TooltipInfo
		local red = { r = 1, g = 0.125, b = 0.125 }
		C_TooltipInfo = { GetItemByID = function(id)
			if id == 1013 then return { lines = { { leftText = "Item" }, { leftText = "Requires Engineering (225)", leftColor = red } } } end
			if id == 2001 then return { lines = { { leftText = "Item" }, { leftText = "Chest", rightText = "Plate", rightColor = red } } } end
			if id == 1014 then return { lines = { { leftText = "Item" }, { leftText = "Requires Level 53", leftColor = red } } } end
			return { lines = { { leftText = "Item" }, { leftText = "Chest", leftColor = { r = 1, g = 1, b = 1 } } } }
		end }
		AH.ForgetUnmet(); AH.Rebuild()
		for _, l in ipairs(AH.state.results) do assert(l.id ~= 1013, "an unmet profession: not shown") end
		assert(#AH.state.results == 3, "the other three stay")
		assert(AH.Unmet(1014, true) == false and AH.Unmet(1014) == true, "a red level line counts only for now")
		assert(AH.Unmet(2001) == true and AH.Unmet(2001, true) == false, "armor you can't wear yet (red on the right): hidden now, not for the next levels")
		C_TooltipInfo = nil
		AH.ForgetUnmet(); AH.Rebuild()
		assert(#AH.state.results == 4, "no tooltip data: all four again")
		C_TooltipInfo = oldTT
	end
	assert(AH.state.results[1].id == 1013 and AH.state.results[#AH.state.results].id == 1006, "best value: cheap and good first")
	-- The column headings sort: Price low first, again high first; Upgrade biggest first, again smallest.
	local cols = BiSPathAuction.cols
	cols[2]._scripts.OnClick(cols[2])
	assert(AH.state.sort == "price" and AH.state.results[1].id == 1013, "Price: the cheapest first")
	cols[2]._scripts.OnClick(cols[2])
	assert(AH.state.sort == "priceHigh" and AH.state.results[#AH.state.results].id == 1013, "Price again: the dearest first")
	BiSPathAuction.sorts[1]._scripts.OnClick(BiSPathAuction.sorts[1]) -- the Sort row: Best value, one sort again
	cols[1]._scripts.OnClick(cols[1])
	assert(AH.state.sort == "pct" and AH.state.results[1].id == 1006, "Upgrade: the biggest first")
	cols[1]._scripts.OnClick(cols[1])
	assert(AH.state.sort == "pctLow" and AH.state.results[#AH.state.results].id == 1006, "Upgrade again: the smallest first")
	-- Two sorts: Upgrade, then Price: upgrade bands highest first, the cheapest first in each.
	BiSPathAuction.sorts[2]._scripts.OnClick(BiSPathAuction.sorts[2]) -- the Sort row: Upgrade alone
	assert(AH.state.sort == "pct" and AH.state.sort2 == nil, "the Sort row: one sort")
	cols[2]._scripts.OnClick(cols[2])
	assert(AH.state.sort == "pct" and AH.state.sort2 == "price" and AH.Banded(), "Price after Upgrade: the second sort")
	local res = AH.state.results
	for i = 2, #res do
		local b1, b2 = AH.Band(res[i - 1], "pct"), AH.Band(res[i], "pct")
		assert(b1 > b2 or (b1 == b2 and res[i - 1].price <= res[i].price), "bands highest first, cheapest first in each")
	end
	assert(BiSPathAuction.bandHeads[1]:IsShown(), "a header over each band")
	cols[2]._scripts.OnClick(cols[2])
	assert(AH.state.sort2 == "priceHigh", "Price again: the dearest first in each band")
	AH.state.sort, AH.state.sort2 = "value", nil; AH.Rebuild()
	AH.state.maxPrice = 100000; AH.Rebuild()
	for _, l in ipairs(AH.state.results) do assert(l.price <= 100000, "under the price cap") end
	AH.state.maxPrice = nil
	AH.state.slot = "w2h"; AH.Rebuild()
	assert(#AH.state.results == 1 and AH.state.results[1].id == 1006, "one slot")
	AH.state.slot = nil; AH.Rebuild()
	-- Kinds and slots.
	AH.state.kind = "jewelry"; AH.Rebuild()
	for _, l in ipairs(AH.state.results) do assert(l.group == "finger" or l.group == "neck", "jewelry only") end
	assert(#AH.state.results == 2, "the ring and the neck")
	AH.state.kind = "weapons"; AH.Rebuild()
	assert(#AH.state.results == 1 and AH.state.results[1].id == 1006, "weapons: the staff")
	AH.state.maxPrice = 500000; AH.Rebuild()
	assert(AH.FilterText():find("Weapons", 1, true) and AH.FilterText():find("under", 1, true), "the filters on, in words")
	assert(BiSPathAuction.status:GetText():find("showing Weapons", 1, true) and BiSPathAuction.clear:IsShown(), "on the status line, with Clear")
	BiSPathAuction.clear._scripts.OnClick(BiSPathAuction.clear)
	assert(AH.FilterText() == nil and AH.state.kind == nil and AH.state.maxPrice == nil, "Clear: every filter off")
	AH.state.kind = "weapons"; AH.Rebuild()
	AH.state.kind = nil; AH.Rebuild()
	-- Random rolls: an item Polestar has no stats for, listed under its bare
	-- name, is scored as its best roll, so the row says so.
	local IDB = Polestar.ItemDB
	local realGet = IDB.Get
	IDB.Get = function(id) if id == 4242 then return { inv = 26, req = 55, class = 2, subclass = 19, stats = { dps = 53 } } end return realGet(id) end
	assert(AH.RollsVary({ id = 4242, name = "Item4242" }), "a bare roll item: rolls vary")
	assert(not AH.RollsVary({ id = 4242, name = "Item4242 of Healing" }), "a listing that names its roll: that roll")
	assert(not AH.RollsVary({ id = 1013, name = "Item1013" }), "an item with its own stats: no rolls")
	-- Searched (a row's click): each listing's roll rated, the best one shown.
	AH.state.found["4242"] = { key = "4242", itemKey = { itemID = 4242, itemSuffix = 0 }, id = 4242, link = "item:4242", price = 1000,
		group = "ranged", slot = "Wand", name = "Item4242" }
	local gainBefore = FLB.GetGain
	FLB.GetGain = function(link)
		local sl = tostring(link)
		if sl:find("::::::5", 1, true) then return 8 elseif sl:find("::::::6", 1, true) then return -1 end
		if sl == "item:4242" then return 9 end -- the bare item: its best roll
		return gainBefore(link)
	end
	AH.Rebuild()
	local function rowOf(id) for _, l in ipairs(AH.state.results) do if l.id == id then return l end end end
	assert(rowOf(4242) and rowOf(4242).rolls, "before the search: the best roll, said so")
	local saveNum, saveInfo = C_AuctionHouse.GetNumItemSearchResults, C_AuctionHouse.GetItemSearchResultInfo
	C_AuctionHouse.GetNumItemSearchResults = function(k) return k.itemID == 4242 and 2 or 0 end
	C_AuctionHouse.GetItemSearchResultInfo = function(k, i)
		if k.itemID ~= 4242 then return nil end
		return ({ { buyoutAmount = 3000, itemLink = "item:4242::::::6" }, { buyoutAmount = 5000, itemLink = "item:4242::::::5" } })[i]
	end
	fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4242 })
	local rated = rowOf(4242)
	assert(rated and not rated.rolls and rated.real == 2 and rated.price == 5000 and rated.link == "item:4242::::::5",
		"after: the best real listing, its price and roll")
	-- No listing an upgrade: the row goes.
	FLB.GetGain = function(link) if tostring(link):find("4242", 1, true) then return -1 end return gainBefore(link) end
	AH.state.rolls = {}
	fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4242 })
	assert(not rowOf(4242), "no roll worth having: gone")
	FLB.GetGain = gainBefore
	C_AuctionHouse.GetNumItemSearchResults, C_AuctionHouse.GetItemSearchResultInfo = saveNum, saveInfo
	AH.state.found["4242"], AH.state.rolls = nil, {}
	AH.Rebuild()
	IDB.Get = realGet
	AH.SlotMenu()
	assert(BiSPathAuction.menu:IsShown() and BiSPathAuction.menu.items[1].label:GetText() == "Any slot", "the slot menu")
	BiSPathAuction.menu.items[2]._scripts.OnClick(BiSPathAuction.menu.items[2])
	assert(AH.state.slot and #AH.state.results == 1, "one slot from the menu")
	AH.state.slot = nil; AH.Rebuild()
	-- More filters: words, a stat, the least upgrade, what you can afford.
	-- Upgrades here: 1001 +50% at 5g, 1004 +20% at 2g, 1006 +100% at 40g, 1013 +10% at 50s.
	local oldStats, oldMoney = GetItemStats, GetMoney
	GetItemStats = function(link) return idOf(link) == 1004 and { ITEM_MOD_INTELLECT_SHORT = 5 } or { ITEM_MOD_STAMINA_SHORT = 3 } end
	GetMoney = function() return 30000 end
	AH.state.query = "item1004"; AH.Rebuild()
	assert(#AH.state.results == 1 and AH.state.results[1].id == 1004, "searched by name")
	AH.state.query = BP.GROUP_LABEL.w2h:lower(); AH.Rebuild()
	assert(#AH.state.results == 1 and AH.state.results[1].id == 1006, "searched by slot")
	AH.state.query = nil
	AH.state.stat = "INTELLECT"; AH.Rebuild()
	assert(#AH.state.results == 1 and AH.state.results[1].id == 1004, "with Intellect")
	AH.state.stat = nil
	AH.state.minPct = 20; AH.Rebuild()
	assert(#AH.state.results == 3, "+20% or more")
	AH.state.minPct = nil
	AH.state.maxPrice = "afford"; AH.Rebuild()
	assert(#AH.state.results == 2, "what you can afford")
	AH.state.stat, AH.state.minPct = "SPIRIT", 5
	assert(AH.FilterText():find("afford", 1, true) and AH.FilterText():find("Spirit", 1, true), "in words")
	AH.PriceMenu()
	assert(BiSPathAuction.menu:IsShown() and BiSPathAuction.menu.items[2].label:GetText():find("afford", 1, true), "the price menu")
	BiSPathAuction.menu.items[1]._scripts.OnClick(BiSPathAuction.menu.items[1])
	assert(AH.state.maxPrice == nil, "any price from the menu")
	AH.UpgradeMenu(); BiSPathAuction.menu.items[3]._scripts.OnClick(BiSPathAuction.menu.items[3])
	assert(AH.state.minPct == AH.UPGRADES[2], "the least upgrade from the menu")
	AH.StatMenu(); BiSPathAuction.menu.items[3]._scripts.OnClick(BiSPathAuction.menu.items[3])
	assert(AH.state.stat == "INTELLECT", "a stat from the menu")
	AH.ClearFilters()
	assert(AH.FilterText() == nil and #AH.state.results == 4, "all cleared")
	GetItemStats, GetMoney = oldStats, oldMoney
	-- No answer: the search moves on and finishes, saying so.
	AH.Scan()
	assert(AH.state.phase == 1, "searching your level")
	AH.Tick(11)
	assert(AH.state.phase == 2 and AH.state.missed == "your level", "no answer: on to the next levels")
	AH.Tick(11)
	assert(not AH.state.scanning and BiSPathAuction.status:GetText():find("no answer", 1, true), "done, and says so")
	-- A send held for the throttle goes out once the server is ready, without its event.
	ready = false; AH.Scan(); ready = true; local before = #sent
	AH.Tick(0.1)
	assert(#sent == before + 1, "sent once ready")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(not AH.state.scanning, "finished")
	-- One row a name: variants whose names haven't loaded fold under the item, at the cheapest.
	local oldInfo0 = GetItemInfo
	GetItemInfo = function() return nil end
	browse = { listing(1006, 70000, 5), listing(1006, 60000, 6), listing(1006, 65000, 6) }
	AH.Scan(); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); browse = {}; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(#AH.state.results == 1 and AH.state.results[1].listings == 2 and AH.state.results[1].price == 60000, "one row, at its cheapest")
	GetItemInfo = oldInfo0
	-- Searches again with the first listings, for what follows.
	browse = { listing(1001, 50000), listing(1004, 20000), listing(1006, 400000), listing(1005, 1000), listing(1003, 100), listing(1013, 5000, 0) }
	AH.Scan(); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); browse = {}; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	-- Nothing found: says so, and what might find some.
	AH.ClearFilters()
	local savedFound = AH.state.found
	AH.state.found = {}; AH.Rebuild()
	assert(BiSPathAuction.status:GetText():find("No gear you can use is listed", 1, true), "nothing listed")
	AH.state.found = savedFound; AH.state.maxPrice = 1; AH.Rebuild()
	assert(BiSPathAuction.status:GetText():find("No upgrades match these filters", 1, true), "filtered out")
	AH.ClearFilters()
	-- Now only, and back to the next five levels: each searches again.
	sent = {}
	AH.ToggleAhead()
	assert(BP.Account().ahPanel.nextLevels == nil and BiSPathAuction.now.on and not BiSPathAuction.ahead.on, "now only: Your level lit")
	assert(AH.state.scanning and #sent == 1, "searched again")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(not AH.state.scanning and #sent == 1, "now only: one query")
	AH.ToggleAhead()
	assert(BP.Account().ahPanel.nextLevels == true and BiSPathAuction.ahead.on and not BiSPathAuction.now.on, "back to the next five levels")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(#sent == 3 and sent[3].minLevel == 51, "the next levels searched again")
	-- Flipped mid-search: the search finishes, then runs once more.
	AH.ToggleAhead()
	assert(AH.state.rescan, "queued")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(AH.state.scanning and not AH.state.rescan and #sent == 4 and sent[4].maxLevel == 50, "the queued search starts, now only")
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(not AH.state.scanning and #sent == 4, "now only, done")
	AH.ToggleAhead()
	fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	assert(not AH.state.scanning and BP.Account().ahPanel.nextLevels == true, "back on, settled")
	-- One row an item and suffix: the same Eagle listed three times is one row at its cheapest.
	AH.state.found = {}
	browse = { listing(1006, 52998, 5), listing(1006, 52098, 6), listing(1006, 55000, 7), listing(1006, 9000, 8) }
	local oldInfo = GetItemInfo
	GetItemInfo = function(link)
		local sfx = tonumber(tostring(link):match("::::::(%d+)"))
		return (sfx and sfx <= 7) and "Dragon Finger of the Eagle" or "Dragon Finger of the Owl"
	end
	AH.Scan(); fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED"); browse = {}; fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	local eagle
	for _, l in ipairs(AH.state.results) do if l.name == "Dragon Finger of the Eagle" then eagle = l end end
	assert(#AH.state.results == 2 and eagle and eagle.listings == 3 and eagle.price == 52098, "folded, at its cheapest")
	GetItemInfo = oldInfo
	-- Prices in coins, not copper.
	assert(BP.Money(52098):find("5", 1, true) and BP.Money(52098):find("Gold", 1, true) and BP.Money(52098):find("20", 1, true), "5g 20s 98c")
	-- A click searches it in the Auction House window; nothing is bought.
	local searched
	AuctionHouseFrame = { SearchBar = { SearchBox = { SetText = function(_, t) searched = t end }, StartSearch = function(self) self.started = true end } }
	assert(AH.Search(eagle) and searched == "Dragon Finger of the Eagle" and AuctionHouseFrame.SearchBar.started, "searched in the game's window")
	assert(#bids == 0, "nothing bought")
	AuctionHouseFrame = nil
	fire("AUCTION_HOUSE_CLOSED")
	assert(not BiSPathAuction:IsShown(), "closes with the Auction House")
	-- Switched off in Settings: it stays shut.
	BP.Settings().ahPanel = false
	fire("AUCTION_HOUSE_SHOW")
	assert(not BiSPathAuction:IsShown(), "off: not shown")
	fire("AUCTION_HOUSE_CLOSED")
	BP.Settings().ahPanel = nil
	FLB.GetGain, FLB.ScoreItem, UnitLevel = oldGain, oldScore, oldLevel
	C_AuctionHouse = nil
end
print("auction ok")
-- Grinds and long things: a chain only a raid gives, a craft's pattern and
-- skill-ups, a crafter for a profession you can't take up.
do
	local C, L = Polestar.Codex, Polestar.Lookup
	local oldItem, oldQuest, oldChain, oldInst = C.Item, C.Quest, L.QuestChain, C.Instance
	local extraItems = {
		[2100] = { sources = { { type = "drop", npc = 900, instance = "mc", chance = 100 } } }, -- a raid-only quest starter
	}
	local q520 = { id = 520, title = "The Savior", start = { item = { 2100 } }, objectives = {} }
	C.Item = function(id) return extraItems[id] or oldItem(id) end
	C.Quest = function(id) if id == 520 then return q520 end return oldQuest(id) end
	L.QuestChain = function(q) if q == 520 then return { q520 } end return oldChain(q) end
	BP.ClearChainCache()
	local bl = { boss = {}, dungeon = {} }
	local pl = L.PlayerInfo()
	local j = BP.JudgeSource({ type = "quest", src = { type = "quest", quest = 520 }, effort = 1200, available = true }, 60, bl, 3000, pl)
	assert(j and j.kind == "raids", "a chain that starts from a raid drop is raid content: " .. tostring(j and j.kind))
	assert(BP.RaidOnly(2100) and not BP.RaidOnly(1004), "raid-only items")
	-- A world boss (Taerar: a boss with no instance) is a raid, not farming.
	local oldNpc = C.Npc
	C.Npc = function(id) if id == 14890 then return { name = "Taerar", level = 63, boss = true, elite = true } end return oldNpc(id) end
	local wb = BP.JudgeSource({ type = "drop", src = { type = "drop", npc = 14890, chance = 8 }, effort = 3600, available = true, chance = 8 }, 60, bl, 3005, pl)
	assert(wb and wb.kind == "raids", "a world boss's drop: raid content, " .. tostring(wb and wb.kind))
	C.Npc = oldNpc
	-- A craft whose pattern is a luck drop: no plan.
	local K = Polestar.Compat
	K.GetSkillRank = function(line) if line == 165 then return 150, 300 end end
	local craft = function(skill, recipeRow)
		return { type = "craft", src = { type = "craft", skillLine = 165, skill = skill, spell = 9 }, available = true, profession = "Leatherworking",
			effort = 300 + (skill - 150) * 45 + (recipeRow and recipeRow.effort or 0), recipe = recipeRow and 2101 or nil, recipeRow = recipeRow }
	end
	local luck = { type = "drop", src = { type = "drop", npc = 902, chance = 0.01 }, chance = 0.01, effort = 12000000, available = true }
	assert(BP.JudgeSource(craft(300, luck), 60, bl, 3001, pl) == nil, "a luck-drop pattern: no plan")
	-- Skill-ups at our rate, shared per profession.
	local a = BP.JudgeSource(craft(300), 60, bl, 3002, pl)
	local b = BP.JudgeSource(craft(250), 60, bl, 3003, pl)
	assert(a.skillNeed and a.skillNeed.seconds == 150 * BP.SKILL_SECONDS and a.seconds == 300 + 150 * BP.SKILL_SECONDS, "skill-ups at our rate")
	assert(b.skillNeed.seconds == 100 * BP.SKILL_SECONDS, "to 250")
	assert(BP.TogetherSeconds({ a, b }) == 600 + 150 * BP.SKILL_SECONDS, "skill-ups once, to the higher skill")
	assert(BP.IsEstimate(a) and not BP.IsEstimate({ seconds = 600 }) and BP.IsEstimate({ seconds = 11 * 3600 }), "grinds and long things are estimates")
	-- A profession you can't take up: someone makes it for you.
	local c = craft(300, luck)
	c.available, c.why = false, "profession"
	local cj = BP.JudgeSource(c, 60, bl, 3004, pl)
	assert(cj and cj.viaCrafter and cj.seconds < 3600 and not cj.skillNeed, "a crafter: no pattern hunt, no skill-ups")
	-- The strip: one line for the profession.
	local reps = BP.RepSummary({ slots = {
		{ slot = { label = "Back" }, pick = { id = 3002 }, src = a },
		{ slot = { label = "Hands" }, pick = { id = 3003 }, src = b },
	} })
	assert(#reps == 1 and reps[1].prof and reps[1].standing == 300 and #reps[1].picks == 2 and reps[1].have == 150, "skill line in the strip")
	K.GetSkillRank = nil
	C.Item, C.Quest, L.QuestChain, C.Instance = oldItem, oldQuest, oldChain, oldInst
	BP.ClearChainCache()
end
print("grinds ok")

-- Sets: read from the game (each drop's set id and the set's name), your
-- class's only, pieces in slot order; Pin missing pins each to its slot.
do
	local P, J, Sets = Polestar, BP.Journal, BP.Sets
	local oldInst, oldEach = P.Codex.Instance, P.Codex.Each
	local strat = { key = "strat", kind = "dungeon", name = "Stratholme", map = 329, levels = { 45, 55, 60 },
		bosses = { { name = "Baron Rivendare", npc = 901, items = { 1004, 1009, 1005, 1010, 1003 } } } }
	P.Codex.Instance = function(k) if k == "strat" then return strat end return oldInst(k) end
	P.Codex.Each = function(kind, fn) if kind == "instance" then fn("strat") return end return oldEach(kind, fn) end
	local SET = { [1004] = 77, [1009] = 77, [1005] = 79, [1010] = 79, [1003] = 78 }
	C_Item.GetItemInfo = function(id)
		return "Item" .. id, "link", 3, 60, 50, "Armor", "Cloth", 1, "", 1, 0, 4, 1, 1, 0, SET[id] or nil, false
	end
	C_Item.GetItemSetInfo = function(sid) return ({ [77] = "Vestments of Testing", [79] = "Mage's Things" })[sid] end
	C_TooltipInfo = { GetItemByID = function(id) return { lines = { { leftText = (id == 1005 or id == 1010) and "Classes: Mage" or "Item" } } } end }
	ITEM_CLASSES_ALLOWED = "Classes: %s"
	J.ForgetTrash(); Sets.Forget(); Sets.Build()
	assert(Sets.Ready(), "built")
	local list = Sets.List()
	assert(#list == 1 and list[1].name == "Vestments of Testing" and list[1].kind == "dungeon",
		"the priest's set only: not the Mage's (its tooltip), not one leather piece: " .. #list)
	local set = list[1]
	assert(set.items[1] == 1009 and set.items[2] == 1004, "pieces in paper doll order: wrist, then ring")
	assert(Sets.SlotKey(1009) == "wrist" and Sets.SlotKey(1004) == "finger1", "each piece's slot")
	wipe(S.pins)
	BP.Toggle("dungeons")
	J.state.kind, J.state.open = "sets", nil
	J.Render()
	assert(J.ui.shownSet and J.ui.shownSet.id == 77 and J.ui.pinAll:IsShown(), "the set shown, with Pin missing pieces")
	local row = J.ui.drops.items[1]
	assert(row:IsShown() and row.d.id == 1009, "its first piece")
	row._scripts.OnClick(row)
	assert(J.ui.detail.pin:IsShown() and J.ui.detail.pin.label:GetText() == "Pin to Wrist", "opened: Pin to its slot")
	J.ui.detail.pin._scripts.OnClick(J.ui.detail.pin)
	assert(S.pins.wrist == 1009 and Sets.Pinned(1009), "pinned to the wrist")
	assert(Sets.PinMissing(set) == 1 and S.pins.finger1 == 1004, "Pin missing: the ring too, the wrist already pinned")
	J.Render()
	assert(J.ui.drops.items[1].fit:GetText() == "pinned", "a pinned piece says so")
	Sets.Unpin(1009)
	assert(S.pins.wrist == nil, "unpinned")
	wipe(S.pins)
	J.state.kind, J.state.open = "dungeon", nil
	BP.Toggle("plan")
	C_Item.GetItemInfo, C_Item.GetItemSetInfo, C_TooltipInfo, ITEM_CLASSES_ALLOWED = nil, nil, nil, nil
	P.Codex.Instance, P.Codex.Each = oldInst, oldEach
	Sets.Forget(); J.ForgetTrash()
end
print("sets ok")

-- Saved plans: kept by name with their pins; shown again with no Optimize.
do
	local p = assert(BP.LastPlan, "a plan to save")
	S.pins.wrist = 1009
	assert(BP.SavePlanAs("  Raid BiS ", p) and BP.SavedPlans()[1].name == "Raid BiS", "saved, its name trimmed")
	assert(BP.SavePlanAs("Raid BiS", p) and #BP.SavedPlans() == 1, "the same name replaces it")
	wipe(S.pins)
	BP.LastPlan = nil
	assert(BP.LoadSavedPlan("Raid BiS"), "loaded")
	assert(BP.LastPlan and BP.LastPlan.savedName == "Raid BiS" and #BP.LastPlan.slots == #p.slots, "its plan shown")
	assert(S.pins.wrist == 1009, "its pins back")
	BP.ResetSettings()
	assert(#BP.SavedPlans() == 1, "a settings reset keeps saved plans")
	BP.DeleteSavedPlan("Raid BiS")
	assert(#BP.SavedPlans() == 0 and not BP.LoadSavedPlan("Raid BiS"), "deleted")
end
print("saved plans ok")

-- Near 60: My level and +5 levels plan for 60 from the level chosen (57 by default).
do
	local oldLevel = UnitLevel
	UnitLevel = function() return 57 end
	BP.SetTarget("now")
	assert(BP.TargetLevel() == 60, "at 57, My level plans for 60")
	S.sixtyFrom = 58
	assert(BP.TargetLevel() == 57, "from 58: still 57")
	S.sixtyFrom = false
	BP.SetTarget("next5")
	assert(BP.TargetLevel() == 60 and BP.SixtyFrom() == nil, "off: +5 levels as before")
	UnitLevel = function() return 52 end
	assert(BP.TargetLevel() == 57, "off: 52 + 5")
	-- A set's piece above the plan's level: the plan goes to 60.
	S.sixtyFrom = nil
	BP.SetTarget("now")
	assert(BP.Sets.Force60(1002, "raid") == "Raid BiS 60" and BP.TargetMode() == "bis" and BP.TargetLevel() == 60, "a raid piece: Raid BiS")
	assert(BP.Sets.Force60(1002, "raid") == nil, "already at 60: no change")
	UnitLevel = oldLevel
	BP.SetTarget("now")
end
print("level 60 ok")

-- BiS as the lists count it: the best item with any source, even one the plan
-- can't use (Truefaith Vestments: a craft whose pattern is luck). It ranks
-- BiS; the plan picks what it can get, which shows as 2nd or Pick.
do
	ENV.items[1030] = { inv = 1, req = 50, class = 4, subclass = 1, stats = { int = 200, sp = 200 } }
	ENV.codexItems[1030] = { sources = { { type = "drop", npc = 902 } } } -- a world drop, chance unknown: no plan
	-- Better still, a quest reward whose chain starts from a raid drop (the
	-- Head of Onyxia's): with raids off, not BiS.
	ENV.items[1031] = { inv = 1, req = 50, class = 4, subclass = 1, stats = { int = 300, sp = 300 } }
	ENV.codexItems[1031] = { sources = { { type = "quest", quest = 521 } } }
	ENV.codexItems[2101] = { sources = { { type = "drop", npc = 900, instance = "mc", chance = 100 } } }
	local oldQ = Polestar.Codex.Quest
	local q521 = { id = 521, title = "Victory for the Alliance", start = { item = { 2101 } }, objectives = {} }
	Polestar.Codex.Quest = function(id) if id == 521 then return q521 end return oldQ(id) end
	local oldChain = Polestar.Lookup.QuestChain
	Polestar.Lookup.QuestChain = function(q, ...) if q == 521 then return { q521 } end return oldChain(q, ...) end
	local oldRaids, oldPvp = S.content.raids, S.content.pvp
	S.content.raids, S.content.pvp = false, false
	BP.ClearCache(); BP.ClearChainCache()
	local plan = ENV.drive(BP)
	local head
	for _, e in ipairs(plan.slots) do if e.slot.key == "head" then head = e end end
	assert(head and head.top and head.top[1] == 1030, "the unplannable head is BiS, not the raid quest's: " .. tostring(head and head.top and head.top[1]))
	for _, tid in ipairs(head.top) do
		assert(tid ~= 1031, "a raid-opened quest's reward: not BiS with raids off")
		assert(tid ~= 1011, "PvP rank gear (a vendor's, behind its rank): not BiS with PvP off")
	end
	assert(head.pick and head.pick.id ~= 1030, "but not the pick")
	assert(type(head.bestWhy) == "string" and head.bestWhy:find("No way to get it", 1, true), "and why not: " .. tostring(head.bestWhy))
	local oldSaved = S.plan
	BP.SavePlan(plan)
	local back
	for _, e in ipairs(BP.RestorePlan().slots) do if e.slot.key == "head" then back = e end end
	assert(back and back.bestWhy == head.bestWhy, "kept through a /reload")
	S.plan = oldSaved
	-- Never BiS for you: a Horde vendor's neck (you're Alliance), honor gear
	-- and rank gear with PvP off.
	for _, e in ipairs(plan.slots) do
		for _, tid in ipairs(e.top or {}) do
			assert(tid ~= 1008 and tid ~= 1021 and tid ~= 1011 and tid ~= 1012, e.slot.key .. ": not yours to get, " .. tid)
		end
	end
	local rank, picked = BP.Moments.PlanRank(head.pick.id)
	-- (A pick you own already isn't one to get: no rank to show for it.)
	assert(head.have or (picked and rank ~= 1), "the pick: not BiS (2nd or Pick)")
	ENV.items[1030], ENV.codexItems[1030], ENV.items[1031], ENV.codexItems[1031], ENV.codexItems[2101] = nil, nil, nil, nil, nil
	Polestar.Codex.Quest, Polestar.Lookup.QuestChain = oldQ, oldChain
	S.content.raids, S.content.pvp = oldRaids, oldPvp
	BP.ClearCache(); BP.ClearChainCache()
	ENV.drive(BP)
end
print("list bis ok")

-- The spec you plan for, everywhere: the tracker, Dungeons tab and Auction
-- House judge with the Plan tab's spec, not FLBiS's own main line.
do
	local oldMode = S.specMode
	S.specMode = "line:2"
	assert(BP.UpgradeOf(1004) == 1.5, "FLBiS's second line (shadow): its gain")
	S.specMode = "spec:discipline" -- a spec FLBiS has no line for: its weights
	local pts, pct = BP.UpgradeOf(1004)
	assert(pts and pts > 0 and pct == nil, "by its weights over an empty slot: " .. tostring(pts))
	assert(BP.SpecScore(1004) and BP.SpecScore(1004) > 0, "its score by the weights")
	S.specMode = oldMode
	assert(BP.UpgradeOf(1004) == 3.5, "back to the main line")
end
print("plan spec ok")

-- The Darkmoon Faire, from the game's calendar: open Dec 7 to 14 in Mulgore,
-- back Jan 4. Its picks show the window; in its last days they go first in
-- the tracker ("ride there now") with a last-chance note.
do
	local today = { year = 2026, month = 12, monthDay = 9, hour = 10, minute = 0 }
	C_DateAndTime = { GetCurrentCalendarTime = function() return today end }
	local function ev(y, m, d1, d2, m2)
		return { title = "Darkmoon Faire", calendarType = "HOLIDAY",
			startTime = { year = y, month = m, monthDay = d1, hour = 0, minute = 1 },
			endTime = { year = y + ((m2 or m) < m and 1 or 0), month = m2 or m, monthDay = d2, hour = 23, minute = 59 } }
	end
	C_Calendar = {
		GetMonthInfo = function(o) local m = 12 + o; return { month = (m - 1) % 12 + 1, year = 2026 + math.floor((m - 1) / 12), numDays = 31 } end,
		GetNumDayEvents = function(o, d) return ((o == 0 and d == 7) or (o == 1 and d == 4)) and 1 or 0 end,
		GetDayEvent = function(o, d) if o == 0 then return ev(2026, 12, 7, 13) end return ev(2027, 1, 4, 10) end,
		GetHolidayInfo = function(o) return { name = "Darkmoon Faire", description = o == 0 and "The Darkmoon Faire has come to Mulgore." or "...in Elwynn Forest." } end,
	}
	local Ev = BP.Events
	Ev.Forget()
	local f = Ev.Faire()
	assert(f and f.open and not f.soon and f.place == "Mulgore", "open in Mulgore, not ending yet")
	assert(Ev.FaireTag() == "Faire until Dec 13", "its window: " .. tostring(Ev.FaireTag()))
	today = { year = 2026, month = 12, monthDay = 12, hour = 10, minute = 0 }
	Ev.Forget()
	f = Ev.Faire()
	assert(f.open and f.soon and Ev.FaireTag() == "Faire ends Sunday", "its last days: " .. tostring(Ev.FaireTag()))
	assert(Ev.FaireLine():find("ride there now", 1, true), "ride there now")
	-- A Faire pick in the plan: first in the tracker, "ride to Mulgore now", one note.
	local fe = { slot = { key = "neck", label = "Neck" }, pick = { id = 1013 }, src = { kind = "faire", seconds = 300 }, why = "best" }
	local oldPlan = BP.LastPlan
	BP.LastPlan = { slots = { { slot = { key = "wrist", label = "Wrist" }, pick = { id = 1009 }, src = { kind = "quests", seconds = 600 } }, fe } }
	local cur = BP.Tracker.Current(BP.LastPlan.slots)
	assert(cur == fe, "the Faire's last days: its pick first")
	assert(BP.NowText(fe):find("ride to Mulgore now", 1, true), "now line: " .. BP.NowText(fe))
	S.faireNoted = nil
	local said = catchChat(Ev.Remind)
	assert(said:find("Last chance", 1, true) and said:find("Item1013", 1, true), "a last-chance note: " .. said)
	assert(catchChat(Ev.Remind) == "", "once a day")
	-- Closed: back Jan 4; its pick waits, the other goes first.
	today = { year = 2026, month = 12, monthDay = 20, hour = 10, minute = 0 }
	Ev.Forget()
	f = Ev.Faire()
	assert(f and not f.open and Ev.FaireTag() == "Faire Jan 4", "closed: when it's back, " .. tostring(Ev.FaireTag()))
	assert(BP.Tracker.Current(BP.LastPlan.slots).pick.id == 1009, "closed: its pick waits")
	assert(BP.NowText(fe):find("closed", 1, true), "now line: closed")
	-- In an instance the calendar's text is secret: no error, and the Faire
	-- read outside is kept.
	local secret = newproxy and newproxy() or {}
	local realEvent = C_Calendar.GetDayEvent
	issecretvalue = function(v) return v == secret end
	C_Calendar.GetDayEvent = function() return { title = secret, iconTexture = secret } end
	today = { year = 2026, month = 12, monthDay = 20, hour = 10, minute = 5 }
	local okS, fs = pcall(Ev.Faire)
	assert(okS and fs and Ev.FaireTag() == "Faire Jan 4", "secret calendar: kept, " .. tostring(fs))
	issecretvalue, C_Calendar.GetDayEvent = nil, realEvent
	BP.LastPlan = oldPlan
	C_Calendar, C_DateAndTime = nil, nil
	Ev.Forget()
end
print("faire ok")

-- A ticket prize (Gelvas Grimegate takes tickets only): no gold price; the
-- cheapest turn-in's items at Auction House prices, else the time to make them.
do
	assert(BP.TicketVendor(14828), "Gelvas Grimegate: ticket redemption")
	local gold, secs, note = BP.TicketCost(19426)
	assert(gold == 0 and secs == 60 * 15 * 60 and note:find("1200 Darkmoon Faire tickets: 60 turn-ins", 1, true), "no prices: the time, " .. tostring(note))
	local M = Polestar.Materials
	local oldPrice = M.Price
	M.Price = function(item, n) if item == 15994 then return 2000 * n elseif item == 15564 then return 5000 * n end return oldPrice(item, n) end
	gold, _, note = BP.TicketCost(19426)
	assert(gold == 2000 * 360 and note:find("360 Thorium Widgets", 1, true), "prices: the cheapest turn-in, " .. tostring(note))
	M.Price = oldPrice
end
print("tickets ok")

-- What vendors really charge: read from the merchant window and kept. Pix
-- Xizzix wants Tarnished Undermine Reals, not the data's gold price.
do
	local bl = { boss = {}, dungeon = {}, item = {} }
	local pl = Polestar.Lookup.PlayerInfo()
	local pix = { type = "vendor", src = { type = "vendor", npc = 227853, cost = 250000 }, effort = 60, available = true, price = 250000 }
	local j = BP.JudgeSource(pix, 60, bl, 272394, pl)
	assert(j and (j.gold or 0) == 0 and j.goldNote:find("100 Tarnished Undermine Reals", 1, true) and j.goldNote:find("Wowhead", 1, true),
		"unread: the guides' 100 Reals, not 25 gold: " .. tostring(j and j.goldNote))
	-- His window, read: 50 Reals.
	UnitGUID = function(u) if u == "npc" then return "Creature-0-1-2-3-227853-0000" end end
	GetMerchantNumItems = function() return 1 end
	GetMerchantItemID = function() return 272394 end
	C_MerchantFrame = { GetItemInfo = function() return { price = 0, hasExtendedCost = true } end }
	GetMerchantItemCostInfo = function() return 1 end
	GetMerchantItemCostItem = function() return 1, 50, "|cff|Hitem:226404::|h[Tarnished Undermine Real]|h|r", nil end
	assert(BP.ReadMerchant() == 1, "one price read")
	assert(BP.ReadMerchant() == 0, "the same again: no change")
	local rec = BP.MerchantPrice(227853, 272394)
	assert(rec and rec.gold == 0 and rec.cur[1].id == 226404 and rec.cur[1].n == 50, "kept by vendor and item")
	local gold, secs, note = BP.RecordedCost(rec, 272394)
	assert(gold == 0 and secs == 50 * 600 and note:find("50 Tarnished Undermine Reals", 1, true), "priced: " .. tostring(note))
	j = BP.JudgeSource(pix, 60, bl, 272394, pl)
	assert(j.goldNote:find("read from the vendor", 1, true), "the plan uses the read price")
	-- Reals you hold count against it.
	C_Item.GetItemCount = function(id) return id == 226404 and 30 or 0 end
	_, secs, note = BP.RecordedCost(rec, 272394)
	assert(secs == 20 * 600 and note:find("you have 30, 20 to go", 1, true), "30 held: 20 to go, " .. tostring(note))
	C_Item.GetItemCount = function(id) return id == 226404 and 60 or 0 end
	_, secs, note = BP.RecordedCost(rec, 272394)
	assert(secs == 0 and note:find("enough", 1, true), "60 held: enough, " .. tostring(note))
	C_Item.GetItemCount = nil
	-- A ticket price read from Gelvas's window.
	_, _, note = BP.RecordedCost({ gold = 0, cur = { { id = 19182, n = 1200 } } }, 19426)
	assert(note:find("1200 Darkmoon Faire tickets", 1, true), "tickets read: " .. tostring(note))
	BP.Account().merchants = nil
	UnitGUID, GetMerchantNumItems, GetMerchantItemID, C_MerchantFrame, GetMerchantItemCostInfo, GetMerchantItemCostItem = nil, nil, nil, nil, nil, nil
end
print("vendor prices ok")

-- Forever's truth over Polestar's data (Forever.lua): T0.5 pieces from their
-- chain quest, not a 100 gold "vendor"; raids and world bosses Forever lacks
-- out; Darkmoon Cards out; missing reputation gates in.
do
	local F, C = BP.Forever, Polestar.Codex
	local oldItem, oldNpc = C.Item, C.Npc
	local recs = {
		[226947] = { sources = { { type = "vendor", npc = 230319, cost = 1000000 }, { type = "vendor", npc = 230317, cost = 1000000 } } },
		[16901] = { sources = { { type = "drop", npc = 11502, instance = "molten-core", chance = 15 }, { type = "quest", quest = 501 } } },
		[19288] = { sources = { { type = "vendor", npc = 14828 } } },
		[23125] = { sources = { { type = "drop", npc = 14890, chance = 16 } } },
		[272958] = { sources = { { type = "vendor", npc = 263570, cost = 143833 } } },
	}
	C.Item = function(id) return recs[id] or oldItem(id) end
	local t05 = F.Patch(226947)
	assert(#t05.sources == 2 and t05.sources[1].type == "quest" and t05.sources[1].quest == 84199 and t05.sources[2].quest == 84206,
		"Virtuous Crown: the priest's Saving the Best for Last, both sides")
	local mc = F.Patch(16901)
	assert(#mc.sources == 1 and mc.sources[1].type == "quest", "Molten Core's drop out, the quest kept")
	assert(#F.Patch(19288).sources == 0 and F.Patch(19288).bpGone == "item", "Darkmoon Card: no source in Forever yet")
	assert(#F.Patch(23125).sources == 0, "a world boss (Taerar): not spawned")
	local g = F.Patch(272958)
	assert(#g.sources == 2 and g.sources[2].type == "rep" and g.sources[2].faction == 2798 and g.sources[2].standing == 8,
		"Darkspear Shoulderguards: Exalted with the Darkspear Raiders")
	assert(F.Patch(226947) == t05, "patched once, kept")
	assert(F.InstanceGone("molten-core") and not F.InstanceGone("strat"), "instances Forever lacks")
	-- Classic and Season of Discovery leftovers (real ids: Classic ends below 200000).
	F.CLASSIC_MAX = 200000
	assert(F.GoneFor(240020, { type = "vendor", npc = 11036 }) and not F.GoneFor(12345, { type = "vendor", npc = 11036 }), "Leonid: SoD stock out, Argent Dawn wares kept")
	assert(F.GoneFor(240040, { type = "vendor", npc = 240248 }), "the Scarlet Quartermaster: Season of Discovery")
	assert(F.GoneFor(21200, { type = "rep", faction = 910 }), "Brood of Nozdormu: Ahn'Qiraj")
	assert(F.GoneFor(16437, { type = "pvp", rank = 10 }) and not F.GoneFor(272656, { type = "pvp", rank = 10 }), "Classic PvP rank gear out, Forever's Premier kept")
	F.CLASSIC_MAX = 0
	assert(F.ItemGone(23125) and F.ItemGone(19288) and not F.ItemGone(16901) and not F.ItemGone(226947), "gone: every source was content Forever lacks")
	-- A quest chain through it (the Head of Nefarian's): not planned.
	recs[2200] = { sources = { { type = "drop", npc = 11583, instance = "blackwing-lair", chance = 100 } } }
	local oldQuest, oldChain = Polestar.Codex.Quest, Polestar.Lookup.QuestChain
	local q530 = { id = 530, title = "The Lord of Blackrock", start = { item = { 2200 } }, objectives = {} }
	Polestar.Codex.Quest = function(id) if id == 530 then return q530 end return oldQuest(id) end
	Polestar.Lookup.QuestChain = function(q, ...) if q == 530 then return { q530 } end return oldChain(q, ...) end
	BP.ClearChainCache()
	local bl2 = { boss = {}, dungeon = {}, item = {} }
	assert(BP.JudgeSource({ type = "quest", src = { type = "quest", quest = 530 }, effort = 1200, available = true }, 60, bl2, 19366, Polestar.Lookup.PlayerInfo()) == nil,
		"a chain that starts from a Blackwing Lair drop: not in Forever")
	-- Upgrades of an item from content Forever lacks, quest after quest: gone too.
	recs[2201] = { sources = { { type = "quest", quest = 531 } } } -- the first ring: needs 2200 (Blackwing Lair)
	recs[2202] = { sources = { { type = "quest", quest = 532 } } } -- its upgrade: needs the first ring
	local q531 = { id = 531, objectives = { { type = "item", id = 2200 } } }
	local q532 = { id = 532, objectives = { { type = "item", id = 2201 } } }
	Polestar.Codex.Quest = function(id) if id == 531 then return q531 elseif id == 532 then return q532 end return oldQuest(id) end
	F.Forget()
	assert(F.ItemGone(2201) and F.ItemGone(2202) and F.QuestGone(532), "an upgrade chain back to Blackwing Lair: gone")
	local q533 = { id = 533, repFaction = 910, repStanding = 5, objectives = {} }
	local prevQ = Polestar.Codex.Quest
	Polestar.Codex.Quest = function(id) if id == 533 then return q533 end return prevQ(id) end
	assert(F.QuestGone(533), "a quest wanting Brood of Nozdormu standing: gone")
	assert(F.RAID_ITEMS[280904] and F.RAID_ITEMS[273913] and F.RAID_ITEMS[273915], "Tier 1 pieces, set and crafted copies: raid content")
	Polestar.Codex.Quest, Polestar.Lookup.QuestChain = oldQuest, oldChain
	BP.ClearChainCache()
	-- A pattern bought with Merchant's Favor: its Favor counted.
	local bl = { boss = {}, dungeon = {}, item = {} }
	local j = BP.JudgeSource({ type = "craft", src = { type = "craft", spell = 1, skillLine = 164, skill = 300 }, effort = 600, available = true }, 60, bl, 250573, Polestar.Lookup.PlayerInfo())
	assert(j and j.goldNote and j.goldNote:find("90 Merchant's Favor", 1, true) and j.seconds >= 90 * 30, "Warder's Waistguard: 90 Merchant's Favor, " .. tostring(j and j.goldNote))
	C.Item, C.Npc = oldItem, oldNpc
end
print("forever ok")

-- Premier PvP gear: its Honor and battleground marks by slot, less what you hold.
do
	ENV.items[1040] = { inv = 1, req = 55, class = 4, subclass = 1, stats = { int = 10 } }
	local secs, note = BP.PremierCost(1040)
	assert(secs == math.floor(9000 / 2500 * 3600) + 300 and note:find("9000 Honor and 15 Alterac Valley marks", 1, true), "head: 9000 Honor, 15 AV marks: " .. tostring(note))
	C_CurrencyInfo = { GetCurrencyInfo = function(id) if id == 1792 then return { quantity = 9000 } end end }
	secs, note = BP.PremierCost(1040)
	assert(secs == math.floor(15 / 6 * 3600) + 300 and note:find("you have 9000 Honor", 1, true), "honor held: the marks are left, " .. tostring(note))
	C_CurrencyInfo = nil
	assert(BP.PremierCost(1040, true) == nil, "a head isn't a rank 14 weapon")
	ENV.items[1040] = nil
end
print("premier ok")

-- A Tier 0.5 set's upgrade path: stages in order, what each takes and gives,
-- its own part of the side chain, and where it stands.
do
	local P = Polestar
	ENV.items[226970] = { inv = 9, req = 0, class = 4, subclass = 4, stats = { str = 10 } } -- Soulforge Bracers
	ENV.items[226975] = { inv = 10, req = 0, class = 4, subclass = 4, stats = { str = 10 } } -- Soulforge Gauntlets
	ENV.items[16722] = { inv = 9, req = 52, class = 4, subclass = 4, stats = { str = 5 } } -- Lightforge Bracers
	ENV.items[16724] = { inv = 10, req = 52, class = 4, subclass = 4, stats = { str = 5 } } -- Lightforge Gauntlets
	local oldQ, oldProg = P.Codex.Quest, P.Lookup.ChainProgress
	local Q = {
		[84150] = { title = "An Earnest Proposition", ["end"] = { npc = { 230319 } }, objectives = { { type = "item", id = 16722, count = 1 }, { type = "item", id = 21150, count = 15 } } },
		[84166] = { title = "Just Compensation", ["end"] = { npc = { 230319 } }, objectives = { { type = "item", id = 16724, count = 1 } } },
	}
	P.Codex.Quest = function(id) return Q[id] or oldQ(id) end
	P.Lookup.ChainProgress = function(q)
		if q == 84150 then return { quests = { { id = 84150, state = "done" } } } end
		if q == 84166 then return { quests = { { id = 84150, state = "done" }, { id = 1, title = "A Supernatural Device", state = "done" }, { id = 2, title = "Return to Deliana", state = "open" }, { id = 84166, state = "open" } } } end
	end
	local path = BP.Sets.Path({ items = { 226975, 226970 } })
	assert(path and #path.stages == 2 and path.stages[1].n == 1 and path.stages[1].title == "An Earnest Proposition", "two stages, in order")
	local s1, s2 = path.stages[1], path.stages[2]
	assert(s1.from[1] == 16722 and s1.to[1] == 226970 and s1.mats[1].id == 21150 and s1.mats[1].count == 15, "stage 1: Lightforge Bracers and 15 samples -> Soulforge Bracers")
	assert(s1.state == "done" and s2.state == "now" and path.done == 1, "stage 1 done, stage 2 next")
	assert(s2.chain.total == 2 and s2.chain.done == 1 and s2.chain.step == "Return to Deliana", "stage 2's own side chain: 1 of 2, next Return to Deliana")
	-- Its steps, for the card: the side chain's, then its own hand-in with the pieces to bring.
	assert(#s2.steps == 3 and s2.steps[1].state == "done" and s2.steps[2].title == "Return to Deliana", "stage 2's steps: the side chain's two")
	local own = s2.steps[3]
	assert(own.turnIn and own.id == 84166 and own.asks[1].id == 16724 and own.asks[1].count == 1, "then the hand-in: the gauntlets to bring")
	-- Gold: An Earnest Proposition takes 20g; stage 1 is done, so nothing left to pay there.
	assert(s1.steps[#s1.steps].gold == 200000 and s1.gold == 0, "20g at stage 1's hand-in, paid")
	-- The card draws: the stage you're on open, its steps' asks as tiles.
	if BP.Journal and BP.Journal.DrawPath and BiSPathFrame then
		BP.Toggle("dungeons")
		BP.Journal.state.kind = "sets"
		local ok, err = pcall(BP.Journal.DrawPath, path, 0)
		assert(ok, "the path draws: " .. tostring(err))
		-- Back to a dungeon: the path's widgets don't stay over its bosses.
		BP.Toggle("dungeons")
		BP.Journal.state.kind = "plan"
		assert(pcall(BP.Journal.Render))
		assert(not BP.Journal.ui.pathIntro:IsShown(), "the path hidden on a dungeon")
		for _, st in ipairs(BP.Journal.ui.stages.items) do assert(not st:IsShown(), "its stages hidden") end
		BP.Toggle("plan")
	end
	-- The road to 60: each worn piece at its stage, and where most of them are.
	local worn = { [1] = 1001, [2] = 1008, [3] = 1012, [9] = 226970, [10] = 16724 }
	local qual = { [1] = 2, [2] = 3, [3] = 4, [9] = 3, [10] = 3 }
	GetInventoryItemID = function(_, inv) return worn[inv] end
	GetInventoryItemQuality = function(_, inv) return qual[inv] end
	assert(BP.Sets.Stage(226970, 9) == 4 and BP.Sets.Stage(16724, 10) == 3, "a Tier 0.5 piece, a Dungeon Set 1 piece")
	assert(BP.Sets.Stage(1001, 1) == 1 and BP.Sets.Stage(1008, 2) == 2 and BP.Sets.Stage(1012, 3) == 5, "a green, a blue, an epic")
	local lad = BP.Sets.Ladder()
	assert(lad.worn == 5 and lad.here == 4 and lad.steps[4].n == 1 and lad.steps[1].n == 1, "five pieces, two (40%) at Tier 0.5 or past it: Tier 0.5")
	-- Seven Tier 0.5 pieces with eight blues (rings, trinkets, weapons lag): Tier 0.5, not blues.
	do
		local oldStage = BP.Sets.Stage
		local stages = { 1, 2, 2, 2, 2, 2, 2, 2, 2, 4, 4, 4, 4, 4, 4, 4, 5 }
		local oldID = GetInventoryItemID
		GetInventoryItemID = function(_, inv) return stages[inv] and (5000 + inv) or nil end
		BP.Sets.Stage = function(id) return stages[id - 5000] end
		local l2 = BP.Sets.Ladder()
		assert(l2.here == 4, "7 Tier 0.5 + 8 blues: you're at Tier 0.5, not " .. tostring(l2.here))
		BP.Sets.Stage, GetInventoryItemID = oldStage, oldID
	end
	if BiSPathFrame then
		BP.Toggle("plan")
		local ok, err = pcall(BP.RunOptimize)
		assert(ok, "the plan draws with the ladder: " .. tostring(err))
	end
	GetInventoryItemID, GetInventoryItemQuality = nil, nil
	-- Another class's set: the same steps, none of your progress.
	local look = BP.Sets.Path({ items = { 226975, 226970 } }, true)
	assert(look.lookup and look.done == 0 and look.stages[1].state == "later" and look.stages[2].steps[1].state == nil, "looked up: nothing done")
	assert(look.stages[2].steps[3].asks[1].have == nil and look.stages[1].gold == 200000, "no counts of yours; the gold in all")
	if BP.Journal and BP.Journal.DrawPath and BiSPathFrame then
		local ok, err = pcall(BP.Journal.DrawPath, look, 0)
		assert(ok, "a looked-up path draws: " .. tostring(err))
	end
	assert(BP.Sets.Path({ items = { 1004 } }) == nil, "not a Tier 0.5 set: no path")
	P.Codex.Quest, P.Lookup.ChainProgress = oldQ, oldProg
	ENV.items[226970], ENV.items[226975], ENV.items[16722], ENV.items[16724] = nil, nil, nil, nil
end
print("upgrade path ok")

-- Keys and attunements: an instance's lock, a door inside one, the steps.
do
	local S = BP.Sets
	local ony = S.Lock("onyxias-lair")
	assert(ony and ony.item == 16309 and ony.who == "each", "Onyxia: the Drakefire Amulet, every raider")
	assert(S.Lock("deadmines") == nil, "no lock on the Deadmines")
	local P = Polestar
	local oldNpc = P.Codex.Npc
	P.Codex.Npc = function(id)
		if id == 9001 then return { name = "General Drakkisath" } end
		if id == 9002 then return { name = "Highlord Omokk" } end
		if id == 9003 then return { name = "Pusillin", wing = "east" } end
		if id == 9004 then return { name = "Immol'thar", wing = "west" } end
		return oldNpc(id)
	end
	assert(S.Lock("blackrock-spire", 9001) and not S.Lock("blackrock-spire", 9002), "the Seal: Upper Blackrock Spire's bosses, not Lower's")
	assert(S.Lock("dire-maul", 9004) and not S.Lock("dire-maul", 9003), "the Crescent Key: the West wing, not the East")
	assert(not S.HasKey(ony), "no amulet yet")
	local ks = S.KeySteps(ony)
	assert(ks and ks.total == 2 and ks.done == 1 and ks.steps[2].id == 6502, "the chain to the amulet, one step done")
	-- A pick that drops behind a lock says so; one in the open part doesn't.
	assert(BP.LockFor({ row = { type = "drop", instance = "blackrock-spire", src = { npc = 9001 } } }) == S.Lock("blackrock-spire"), "a drop behind the Seal")
	assert(BP.LockFor({ row = { type = "drop", instance = "blackrock-spire", src = { npc = 9002 } } }) == nil, "a Lower Blackrock Spire drop")
	assert(BP.LockFor({ row = { type = "quest" }, bundle = { key = "i:onyxias-lair" } }) == ony, "a quest done in Onyxia's Lair")
	if BP.Journal and BP.Journal.DrawLock and BiSPathFrame then
		BP.Toggle("dungeons")
		local ok, err = pcall(BP.Journal.DrawLock, ony, 0)
		assert(ok, "the lock card draws: " .. tostring(err))
	end
	-- A key is a grind: two picks behind the Seal count its chain once.
	local kn = { key = "key:blackrock-spire", inst = "blackrock-spire", name = "Seal of Ascension", seconds = 3000 }
	assert(BP.TogetherSeconds({ { seconds = 4000, keyNeed = kn }, { seconds = 5000, keyNeed = kn } }) == 1000 + 2000 + 3000, "the Seal's chain once")
	assert(BP.KeySeconds(S.Lock("dire-maul")) > 0 and BP.KeySeconds(ony) > 0, "a key's time: a run, or its chain")
	-- The Plan's grind strip lists it, with the picks it opens.
	local fake = { slots = { { slot = { key = "head" }, pick = { id = 1001 }, src = { keyNeed = kn } }, { slot = { key = "chest" }, pick = { id = 1002 }, src = { keyNeed = kn } } } }
	local found
	for _, f in ipairs(BP.RepSummary(fake)) do if f.keyLock then found = f end end
	assert(found and found.name == "Seal of Ascension" and #found.picks == 2, "one line for the Seal, two picks")
	-- A rogue with the Lockpicking opens Scholomance without the key.
	local oldClass, oldN, oldInfo = UnitClass, GetNumSkillLines, GetSkillLineInfo
	UnitClass = function() return "Rogue", "ROGUE" end
	GetNumSkillLines = function() return 1 end
	GetSkillLineInfo = function() return "Lockpicking", false, nil, 285 end
	assert(S.HasKey(S.Lock("scholomance")) and not S.HasKey(ony), "picks open Scholomance, not Onyxia")
	UnitClass, GetNumSkillLines, GetSkillLineInfo = oldClass, oldN, oldInfo
	-- Every class's sets: the list can widen past yours.
	assert(#BP.Sets.List(true) >= #BP.Sets.List(), "every class's sets include yours")
	P.Codex.Npc = oldNpc
end
print("keys ok")

-- The Gear tab: each slot's pick from the plan, and its best when that's
-- another item; a done slot shows neither.
do
	local plan = BP.LastPlan
	local head
	for _, e in ipairs(plan and plan.slots or {}) do if (e.slot.key or e.slot) == "head" then head = e end end
	assert(head and type(head.top) == "table" and #head.top >= 1 and #head.top <= 5 and #head.topScore == #head.top, "the head's list, up to five, with scores")
	for i = 2, #head.topScore do assert(head.topScore[i] <= head.topScore[i - 1], "best first") end
	if BP.BisView and BiSPathFrame then
		BP.Toggle("bis")
		local ok, err = pcall(BP.BisView.Render)
		assert(ok, "the Gear tab draws: " .. tostring(err))
		local V = BP.BisView
		local r = V.ui.rows.head
		assert(r.ranks == nil and #r.fan == 2, "a pick and a best, not a 1st-to-5th fan")
		local v = V._slotView(plan, "head")
		if v.done then
			assert(not r.fan[1]:IsShown() and not r.fan[2]:IsShown(), "a done slot shows nothing to get")
		else
			local want = (v.pick and v.pick ~= v.worn) and v.pick or v.best
			assert(r.fan[1].item == want, "the plan's pick first out from what you wear")
			if v.pick and v.best ~= v.pick and v.best ~= v.worn then assert(r.fan[2].item == v.best and r.fan[2].role == "best", "then the slot's best") end
		end
		-- Done: wearing the plan's pick (though not the best) frames the slot in gold.
		local oldInv = GetInventoryItemID
		local hands
		for _, e in ipairs(plan.slots) do if (e.slot.key or e.slot) == "hands" then hands = e end end
		if hands and hands.pick then
			GetInventoryItemID = function(_, inv) if inv == 10 then return hands.pick.id end return oldInv and oldInv("player", inv) end
			assert(pcall(V.Render))
			assert(V.ui.rows.hands.done and not V.ui.rows.hands.fan[1]:IsShown(), "the pick worn: the slot done")
			GetInventoryItemID = oldInv
		end
		-- Done too: the plan finds nothing better than what you wear (set
		-- bonuses counted), though its pick scores higher alone.
		if hands and hands.pick then
			local oldHave = hands.have
			hands.have = true
			GetInventoryItemID = function(_, inv) if inv == 10 then return 99999 end return oldInv and oldInv("player", inv) end
			assert(pcall(V.Render))
			assert(V._slotView(plan, "hands").beats and V.ui.rows.hands.done, "worn beats the pick with its set: done")
			GetInventoryItemID, hands.have = oldInv, oldHave
		end
		-- The second ring leaves out the first ring's BiS.
		assert(V._slotView(plan, "finger2").best == nil or V._slotView(plan, "finger2").best ~= V._slotView(plan, "finger1").best, "ring 2 isn't ring 1's BiS again")
		V.state.slot = "head"
		assert(pcall(V.Render), "the chosen slot's pick and best in the middle")
		-- Open FLBiS: its slash command.
		local opened
		SlashCmdList = SlashCmdList or {}
		local oldCmd = SlashCmdList.FOREVERLEVELINGBIS
		SlashCmdList.FOREVERLEVELINGBIS = function(msg) opened = msg end
		assert(V.OpenFLBiS() and opened == "", "FLBiS opened")
		SlashCmdList.FOREVERLEVELINGBIS = nil
		assert(V.OpenFLBiS() == false, "no FLBiS: said, not an error")
		SlashCmdList.FOREVERLEVELINGBIS = oldCmd
		-- Your character in the plan's picks, always, over your race's Dressing Room backdrop.
		UnitRace = function() return "Human", "Human" end
		local okT, errT = pcall(V.Render)
		assert(okT, "the middle draws: " .. tostring(errT))
		assert(V.ui.detail.model:IsShown() and V.ui.detail.try == nil, "the character shown, no Try on button")
		assert(V.ui.detail.lines[1]:IsShown() or not V._slotView(plan, V.state.slot).pick, "the slot's words under it")
		UnitRace = nil
	end
end
-- A worn trinket whose use or proc FLBiS doesn't score: a gain over it is
-- the whole new item, and the tooltips say so.
do
	local IDB = Polestar.ItemDB
	local oldGet, oldInv, oldScore, oldSpell = IDB.Get, GetInventoryItemID, BP.SpecScore, C_Item.GetItemSpell
	IDB.Get = function(id) if id == 7001 or id == 7002 then return { id = id, inv = 12 } end return oldGet(id) end
	GetInventoryItemID = function(_, inv) if inv == 13 then return 7002 end return nil end
	BP.SpecScore = function(id) if id == 7002 then return nil end return oldScore(id) end
	C_Item.GetItemSpell = function(id) if id == 7002 then return "Guardian's Proc" end end
	local w = BP.UnscoredWorn(7001)
	assert(w and w[1] == 7002 and BP.UnscoredNote(7001):find("scores 0 here"), "the worn trinket's use or proc noted")
	C_Item.GetItemSpell = function() return nil end
	assert(BP.UnscoredWorn(7001) == nil, "no effect: a 0 score is just a weak item, no note")
	IDB.Get, GetInventoryItemID, BP.SpecScore, C_Item.GetItemSpell = oldGet, oldInv, oldScore, oldSpell
end
print("bis view ok")

-- Look-ups: another class's lists, quietly; your plan and settings untouched.
do
	local function drive()
		for _ = 1, 10000 do
			local busy = false
			for _, f in ipairs(frames) do
				local u = f._scripts.OnUpdate
				if u then busy = true; u(f, 0.016) end
			end
			if not busy then break end
		end
	end
	drive() -- (any run an earlier test started, done first)
	local mine, real = BP.LastPlan, BP.Settings()
	local wasMode = real.targetMode
	BP._forgetLog() -- as after logging in, before any Optimize
	local got
	BP.Optimize(function() end, function(p) got = p end,
		{ quiet = true, classFile = "WARRIOR", spec = "arms", settings = { targetMode = "bis", target = false, effort = "high", pins = {} } })
	assert(BP.IsLookingUp() and not BP.IsOptimizing(), "a look-up isn't your plan's run")
	drive()
	assert(got and got.classFile == "WARRIOR" and got.exact == false and got.targetMode == "bis", "the warrior's Raid 60 lists, by weights")
	assert(BP.LastPlan == mine and BP.Settings() == real and real.targetMode == wasMode, "your plan and settings as they were")
	-- Your plan asked for while a look-up works: it waits, then runs.
	local order = {}
	BP.Optimize(function() end, function() order[#order + 1] = "look" end, { quiet = true, classFile = "MAGE" })
	BP.Optimize(function() end, function() order[#order + 1] = "plan" end)
	drive()
	assert(order[1] == "look" and order[2] == "plan", "the plan's run queued behind the look-up")
	-- Your characters: keys and Tier 0.5 stages recorded.
	local c = BP.Alts.Record(false)
	assert(type(c.keys) == "table" and type(c.t05) == "table", "keys and stages recorded")
	local chars = BP.Alts.Characters()
	assert(chars[1] and chars[1].me, "you first")
	-- The Sets view for one class.
	assert(type(BP.Sets.List("WARRIOR")) == "table", "a class's sets")
end
print("lookups ok")

-- A craft whose every pattern is gone on Forever (a Zandalar Tribe pattern,
-- Zul'Gurub's) can't be made: its craft source goes; a trainer's stays.
do
	local P = Polestar
	local oldT, oldI = P.Codex.RecipeTrainers, P.Codex.RecipeItems
	ENV.codexItems[9555] = { name = "Pattern: Bloodvine Vest", sources = { { type = "vendor", npc = 1, cost = 50000 }, { type = "rep", faction = 270, npc = 1, standing = 7 } } }
	ENV.codexItems[9556] = { name = "Bloodvine Vest", sources = { { type = "craft", spell = 555, skillLine = 197, skill = 300 } } }
	ENV.codexItems[9557] = { name = "Trained Robe", sources = { { type = "craft", spell = 556, skillLine = 197, skill = 250 } } }
	P.Codex.RecipeTrainers = function(sp) if sp == 556 then return { 2 } end end
	P.Codex.RecipeItems = function(sp) if sp == 555 or sp == 556 then return { 9555 } end end
	assert(BP.Forever.CraftGone(555) and not BP.Forever.CraftGone(556), "Zandalar's pattern gone; a trainer's craft stays")
	assert(#BP.Forever.Patch(9556).sources == 0 and #BP.Forever.Patch(9557).sources == 1, "the vest has no way left; the robe does")
	ENV.codexItems[9555], ENV.codexItems[9556], ENV.codexItems[9557] = nil, nil, nil
	P.Codex.RecipeTrainers, P.Codex.RecipeItems = oldT, oldI
end
print("crafts ok")

-- A raid chest Forever lacks (Naxxramas's Four Horsemen Chest) takes its loot
-- with it; a battleground reputation's reward is PvP's.
do
	local P = Polestar
	local oldObj = P.Codex.Object
	P.Codex.Object = function(id) if id == 181366 then return { name = "Four Horsemen Chest", instance = "naxxramas" } end end
	assert(BP.Forever.Gone({ type = "object", object = 181366 }) == "instance", "the chest's raid is gone")
	assert(BP.Forever.Gone({ type = "object", object = 1 }) == nil, "another object stays")
	P.Codex.Object = oldObj
	ENV.codexItems[9600] = { name = "Ironbark Staff", sources = { { type = "vendor", npc = 7 }, { type = "rep", faction = 509, npc = 7, standing = 8 } } }
	assert(BP.IsPvpItem(9600) == "bgrep", "League of Arathor's staff: PvP")
	ENV.codexItems[9600] = nil
end
print("gone chests ok")

-- BiS lists count any armor a class wears; the plan, its own type only.
do
	local leather = { inv = 3, class = 4, subclass = 2, req = 58 }
	assert(not BP.Usable(leather, "WARRIOR", 60) and BP.Usable(leather, "WARRIOR", 60, true), "a warrior's leather: a BiS list's, not the plan's")
	assert(not BP.Usable({ inv = 3, class = 4, subclass = 4, req = 58 }, "ROGUE", 60, true), "never heavier than yours")
	assert(BP.DefaultSetup("MAGE", "frost") == "held" and BP.DefaultSetup("DRUID", "feral") == "twohand", "the guides' weapons")
	assert(BP.Forever.NpcGone(15114), "Gahz'ranka is Zul'Gurub's")
end
print("armor ok")

-- Dual talent and gear sets: the active talents' spec, each set's spec.
do
	local FLB = BP.FLB()
	local oldLines, oldW = FLB.GetSpecLines, FLB.GetWeights
	FLB.GetSpecLines = function() return { { spec = "holy", setup = "twohand", talents = 1 }, { spec = "shadow", setup = "twohand", talents = 2 } } end
	FLB.GetWeights = function(_, spec) if spec == "shadow" then return { sp = 1, splpwr = 1, hitPct = 10 } end return { splheal = 1, spi = 0.5 } end
	C_SpecializationInfo = { GetActiveSpecGroup = function() return 2 end }
	ENV.items[9701] = { inv = 1, req = 58, class = 4, subclass = 1, stats = { heal = 40, spi = 10 } } -- a healer's hood
	ENV.items[9702] = { inv = 1, req = 58, class = 4, subclass = 1, stats = { sp = 25, hit = 1 } }    -- a caster's hood
	C_EquipmentSet = {
		GetEquipmentSetIDs = function() return { 1, 2 } end,
		GetEquipmentSetInfo = function(id) if id == 1 then return "Raid", 1, 1, true else return "Dungeons", 1, 2, false end end,
		GetItemIDs = function(id) return { [1] = id == 1 and 9701 or 9702 } end,
	}
	BP.ForgetGearSets()
	assert(BP.ActiveTalentSet() == 2 and BP.ActiveSpec() == "shadow", "Secondary talents: Shadow")
	local by = BP.GearSetSpecs()
	assert(by.holy and by.holy.name == "Raid" and by.shadow and by.shadow.name == "Dungeons", "each set to the spec its gear is for")
	local st = BP.SpecState()
	assert(st.set and st.set.name == "Dungeons" and not st.setOn and st.wearingSpec == "holy", "Shadow talents in the Holy set")
	local kind = BP.SpecMismatch(nil)
	assert(kind == "gear", "says so, with a click to swap")
	-- A plan made for Holy, talents now Shadow.
	local k2 = BP.SpecMismatch({ spec = "holy" })
	assert(k2 == "plan", "a Holy plan in Shadow talents")
	-- Two sets: swapping talents shows the set for the spec you're in now.
	local st2 = BP.Settings()
	local oldMode, oldActive, oldPlans, oldPlan = st2.specMode, st2.activeSet, BP.SetPlans, BP.LastPlan
	local function copyPlan(spec) local p = {}; for k2, v in pairs(BP.LastPlan) do p[k2] = v end; p.spec = spec; return p end
	BP.SetPlans = { copyPlan("holy"), copyPlan("shadow") }
	st2.specMode, st2.activeSet = "sets", 1
	BP.Fire("SPEC")
	assert(st2.activeSet == 2 and BP.LastPlan == BP.SetPlans[2], "Shadow talents: the Shadow set's plan")
	st2.specMode, st2.activeSet, BP.SetPlans, BP.LastPlan = oldMode, oldActive, oldPlans, oldPlan
	FLB.GetSpecLines, FLB.GetWeights = oldLines, oldW
	C_SpecializationInfo, C_EquipmentSet = nil, nil
	ENV.items[9701], ENV.items[9702] = nil, nil
	BP.ForgetGearSets()
end
print("spec sets ok")

-- An enchanting material comes from disenchanting: not gone, whatever drops
-- the data lists (Greater Eternal Essence, The Ectoplasmic Distiller's).
do
	ENV.codexItems[16203] = { name = "Greater Eternal Essence", sources = { { type = "drop", instance = "naxxramas", npc = 1 } } }
	assert(not BP.Forever.ItemGone(16203), "disenchanted, so never gone")
	ENV.codexItems[16203].sources = { { type = "drop", instance = "zulgurub", npc = 1 } }
	assert(not BP.RaidOnly(16203), "nor raid-only")
	ENV.codexItems[9801] = { name = "Some Naxx Thing", sources = { { type = "drop", instance = "naxxramas", npc = 1 } } }
	assert(BP.Forever.ItemGone(9801), "a raid-only thing still is")
	ENV.codexItems[16203], ENV.codexItems[9801] = nil, nil
end
print("disenchant ok")

-- Quests to have before your runs: the plan's quests by where they're done.
do
	local P = Polestar
	local oldProg, oldQI = P.Lookup.ChainProgress, BP.QuestInstance
	P.Lookup.ChainProgress = function(q)
		return { quests = { { id = 7001, title = "Done Already", state = "done" }, { id = 7002, title = "In The Log", state = "log" },
			{ id = 7003, title = "Take Me", state = "open" }, { id = q, title = "The Reward", state = "later" } } }
	end
	BP.QuestInstance = function(q) if q == 7003 or q == 7002 then return { key = "strat", name = "Stratholme", kind = "dungeon" } end end
	local plan = { slots = { { pick = { id = 1001 }, src = { row = { type = "quest", src = { quest = 7004 } } } } } }
	local qb = BP.QuestsBeforeRuns(plan)
	local strat = qb.places[1]
	assert(strat and strat.name == "Stratholme" and #strat.quests == 2 and strat.quests[1].state == "log" and strat.quests[2].state == "open", "Stratholme: in the log, then to take")
	assert(qb.places[#qb.places].kind == "world" and qb.places[#qb.places].quests[1].id == 7004, "the reward quest elsewhere, later")
	assert(qb.open == 1 and qb.log == 1, "one to pick up, one in the log")
	P.Lookup.ChainProgress, BP.QuestInstance = oldProg, oldQI
	if BiSPathFrame then
		local ok, err = pcall(BP.Toggle, "guide")
		assert(ok, "the Checklist draws: " .. tostring(err))
	end
end
print("quests before runs ok")

-- The route takes every quest you can take now first, then the runs.
do
	local P = Polestar
	local oldQ, oldBlock, oldInfo, oldK = P.Codex.Quest, P.Lookup.QuestBlock, P.Lookup.PlayerInfo, P.Compat
	P.Codex.Quest = function(id)
		if id == 7101 or id == 7102 then return { id = id, pre = {} } end
		if id == 7103 then return { id = id, pre = { 7101 } } end -- after 7101: not yet
		return oldQ(id)
	end
	P.Lookup.QuestBlock = function() return nil end
	P.Lookup.PlayerInfo = function() return { class = "PRIEST", level = 60 } end
	P.Compat = { IsQuestCompleted = function() return false end, IsOnQuest = function() return false end, GetFactionStanding = oldK.GetFactionStanding }
	local steps = {
		{ goals = { { t = "accept", quest = 7101 } } },
		{ goals = { { t = "kill", npc = 1 } } },
		{ goals = { { t = "accept", quest = 7103 } } },
		{ goals = { { t = "accept", quest = 7102 } } },
	}
	local out = BP.PickupsFirst(steps)
	local firstTwo = { out[1].goals[1].quest, out[2].goals[1].quest }
	table.sort(firstTwo)
	assert(firstTwo[1] == 7101 and firstTwo[2] == 7102, "the two you can take now, first")
	assert(out[3].goals[1].t == "kill" and out[4].goals[1].quest == 7103, "then the rest, the chain's next one in its turn")
	P.Codex.Quest, P.Lookup.QuestBlock, P.Lookup.PlayerInfo, P.Compat = oldQ, oldBlock, oldInfo, oldK
end
print("pickups first ok")

-- Set bonuses read from the game's tooltip: a piece carries its share of the
-- next bonus it helps reach, counting the pieces you hold in other slots.
do
	local S = BP.Sets
	assert(S._bonusStats("Restores 8 mana per 5 sec.").manargn == 8, "mana per 5")
	assert(S._bonusStats("Increases damage and healing done by magical spells and effects by up to 23.").splpwr == 23, "spell power")
	assert(math.abs(S._bonusStats("Your spellcasts have a 5% chance to energize you for 200 mana.").manargn - 20) < 1e-9, "a mana proc, as mana per 5")
	assert(S._bonusStats("+8 All Resistances.") == nil, "resistances: not in any weights")
	assert(S._bonusStats("Increases Spirit by 10.").spi == 10, "Tier 1's Spirit")
	local hd = S._bonusStats("Increases healing done by up to 26 and damage done by up to 9 for all magical spells and effects.")
	assert(hd.splheal == 26 and hd.spldmg == 9, "Tier 1's healing and damage")
	assert(S._bonusStats("Improves your chance to hit by 1.0%.").hitPct == 1, "a decimal percent")
	local oldGet, oldInfo, oldCInfo, oldTT, oldInv = Polestar.ItemDB.Get, GetItemInfo, C_Item and C_Item.GetItemInfo, C_TooltipInfo, GetInventoryItemID
	local VIRT = { [8001] = 10, [8002] = 9, [8003] = 6 } -- Mitts (hands), Bracers (wrist), Belt (waist)
	Polestar.ItemDB.Get = function(id) if VIRT[id] then return { id = id, inv = VIRT[id], quality = 4 } end return oldGet(id) end
	local function info(id)
		if not VIRT[id] then return nil end
		local r = { "Virtuous" .. id }
		for i = 2, 15 do r[i] = 0 end
		r[16] = 1675 -- GetItemInfo's 16th value: the set id
		return unpack(r, 1, 16)
	end
	GetItemInfo = info
	if C_Item then C_Item.GetItemInfo = info end
	C_TooltipInfo = { GetItemByID = function() return { lines = {
		{ leftText = "Vestments of the Virtuous (1/8)" },
		{ leftText = "(2) Set: +8 All Resistances." },
		{ leftText = "(3) Set: Restores 8 mana per 5 sec." },
		{ leftText = "(4) Set: Your spellcasts have a 5% chance to energize you for 200 mana." },
	} } end }
	GetInventoryItemID = function(_, inv) return inv == 9 and 8002 or nil end -- the Bracers, worn
	S.ForgetHeld()
	local w = { manargn = 1.28, int = 0.71 }
	-- One piece held: three pieces give 8 mp5 (half each for the next two),
	-- four give 28 (a third each for the next three): the better share.
	local mitts = S.BonusCredit(8001, w)
	assert(math.abs(mitts - (8 + 20) * 1.28 / 3) < 1e-6, "a third of the four-piece bonus: " .. tostring(mitts))
	-- The worn Bracers count their own slot out (as any wrist would): no
	-- other piece held, a quarter of the four-piece bonus.
	assert(math.abs(S.BonusCredit(8002, w) - (8 + 20) * 1.28 / 4) < 1e-6, "the worn piece's own slot left out")
	assert(S.BonusCredit(1004, w) == 0, "an item in no set")
	-- A kept read without its lines' text (half loaded, or an older version's): read again.
	local acct = BP.Account()
	acct.setBonuses = acct.setBonuses or {}
	local keptOld = acct.setBonuses[1675]
	acct.setBonuses[1675] = { { n = 2, stats = {} } }
	S._ForgetBonuses()
	assert(math.abs(S.BonusCredit(8001, w) - (8 + 20) * 1.28 / 3) < 1e-6, "a bare kept read is read again from the tooltip")
	assert(acct.setBonuses[1675] == nil or (acct.setBonuses[1675][1] and acct.setBonuses[1675][1].text), "the bare one isn't kept")
	-- A kept read's stats come from its text again (a wording learned since counts).
	acct.setBonuses[1675] = { { n = 3, text = "Restores 8 mana per 5 sec.", stats = {} } }
	S._ForgetBonuses()
	assert(math.abs(S.BonusCredit(8001, w, true) - 8 * 1.28 / 3) < 1e-6, "stats read from the kept text")
	acct.setBonuses[1675] = keptOld
	S._ForgetBonuses()
	-- Wearing three pieces, a non-set wrist in place of the Bracers: 3 to 2, the (3) bonus lost.
	GetInventoryItemID = function(_, inv) return (inv == 9 and 8002) or (inv == 10 and 8001) or (inv == 6 and 8003) or nil end
	S.ForgetHeld()
	local loss = S.LossOf(1004, 8002)
	assert(loss and loss.from == 3 and loss.to == 2 and loss.lost == "Restores 8 mana per 5 sec.", "the bonus given up: " .. tostring(loss and loss.lost))
	assert(S.LossOf(8001, 8002) == nil, "another piece of the same set: nothing lost")
	assert(S.LossOf(8001, 1004) == nil, "nothing worn from a set: nothing lost")
	-- Three worn: the Mitts carry half the four-piece bonus for a swap; for
	-- Raid BiS (fresh) what you wear doesn't count, a quarter as any set's piece.
	assert(math.abs(S.BonusCredit(8001, w) - 28 * 1.28 / 2) < 1e-6, "a swap: half the four-piece bonus")
	assert(math.abs(S.BonusCredit(8001, w, true) - 28 * 1.28 / 4) < 1e-6, "Raid BiS: a quarter, worn or not")
	-- Every bonus line active (no counts shown): the top one sits at the
	-- pieces you wear. Four worn, two lines: (3) and (4), not (2) and (3), so
	-- taking one off loses the top bonus (Virtuous at 7 of 8: its +23).
	local SET2 = { [8011] = 10, [8012] = 9, [8013] = 6, [8014] = 7 }
	local function info2(id)
		if not SET2[id] then return info(id) end
		local r = { "Other" .. id }
		for i = 2, 15 do r[i] = 0 end
		r[16] = 1676
		return unpack(r, 1, 16)
	end
	Polestar.ItemDB.Get = function(id) if SET2[id] then return { id = id, inv = SET2[id], quality = 4 } end if VIRT[id] then return { id = id, inv = VIRT[id], quality = 4 } end return oldGet(id) end
	GetItemInfo = info2
	if C_Item then C_Item.GetItemInfo = info2 end
	C_TooltipInfo = { GetItemByID = function() return { lines = {
		{ leftText = "Other Set (4/6)" },
		{ leftText = "Set: Restores 8 mana per 5 sec." },
		{ leftText = "Set: Increases damage and healing done by magical spells and effects by up to 23." },
	} } end }
	GetInventoryItemID = function(_, inv) return (inv == 10 and 8011) or (inv == 9 and 8012) or (inv == 6 and 8013) or (inv == 7 and 8014) or nil end
	S.ForgetHeld()
	local l2 = S.LossOf(1004, 8012)
	assert(l2 and l2.from == 4 and l2.lost == "Increases damage and healing done by magical spells and effects by up to 23.",
		"4 worn, every line active: the top one is at 4, lost: " .. tostring(l2 and l2.lost))
	Polestar.ItemDB.Get, GetItemInfo, C_TooltipInfo, GetInventoryItemID = oldGet, oldInfo, oldTT, oldInv
	if C_Item then C_Item.GetItemInfo = oldCInfo end
	S.ForgetHeld()
end
print("set bonuses ok")

-- Near-ties on the BiS tab: scores within 3% of a run's first share its rank.
do
	local r, t = BP._tieRanks({ 48, 44.4, 43.5, 43.2, 40 }, 5)
	assert(r[1] == 1 and not t[1], "the best alone")
	assert(r[2] == 2 and r[3] == 2 and r[4] == 2 and t[2] and t[4], "44.4, 43.5, 43.2: joint 2nd")
	assert(r[5] == 5 and not t[5], "40: 5th on its own")
end
print("tie ranks ok")

-- How a material is had: only quests give a Cenarion badge, so it is a quest
-- reward, not something to buy at the auction house.
do
	assert(BP._wayOf(1005) == "quest", "a quest reward only: " .. tostring(BP._wayOf(1005)))
	assert(BP._wayOf(1004) == "loot" and BP._wayOf(1008) == "vendor", "a drop, a vendor's")
end
print("material ways ok")
-- A chain with a step inside a dungeon (Nekrum's Medallion, in Zul'Farrak,
-- before Saving Sharpbeak) is a dungeon's, whatever its reward quest asks;
-- one with an elite to kill on the way needs a group.
do
	local L, C = Polestar.Lookup, Polestar.Codex
	local savedQuest, savedChain, savedNpc, savedInst = C.Quest, L.QuestChain, C.Npc, C.Instance
	local qs = {
		[2991] = { id = 2991, title = "Nekrum's Medallion", objectives = { { type = "kill", id = 970 } } },
		[2994] = { id = 2994, title = "Saving Sharpbeak", objectives = {} },
		[92833] = { id = 92833, title = "Ve'han's Fall", objectives = { { type = "kill", id = 971 } } },
		[93848] = { id = 93848, title = "Work Well Done", objectives = {} },
	}
	C.Quest = function(id) return qs[id] or savedQuest(id) end
	C.Npc = function(id)
		if id == 970 then return { name = "Nekrum Gutchewer", instance = "zf" } end
		if id == 971 then return { name = "Ve'han Talongrasp", elite = true, level = 60 } end
		return savedNpc(id)
	end
	C.Instance = function(k) if k == "zf" then return { key = "zf", name = "Zul'Farrak", kind = "dungeon" } end return savedInst(k) end
	L.QuestChain = function(q)
		if q == 2994 then return { qs[2991], qs[2994] } end
		if q == 93848 then return { qs[92833], qs[93848] } end
		return { qs[q] or savedQuest(q) }
	end
	BP.ClearChainCache()
	local _, _, f = BP.ChainSeconds(2994)
	assert(f.dungeon and f.dungeon.name == "Zul'Farrak" and f.dungeon.quest == "Nekrum's Medallion", "the dungeon step is found")
	local j = BP.JudgeSource({ type = "quest", src = { quest = 2994 }, available = true, effort = 600, label = "Saving Sharpbeak" }, 60, { boss = {}, dungeon = {}, item = {} }, 7001, nil)
	assert(j and j.kind == "dungeons" and j.dungeonStep and j.dungeonStep.name == "Zul'Farrak", "so the chain is a dungeon's: " .. tostring(j and j.kind))
	local _, _, f2 = BP.ChainSeconds(93848)
	assert(f2.elite == "Ve'han's Fall" and not f2.dungeon, "an elite on the way, no dungeon")
	local j2 = BP.JudgeSource({ type = "quest", src = { quest = 93848 }, available = true, effort = 600, label = "Work Well Done" }, 60, { boss = {}, dungeon = {}, item = {} }, 7002, nil)
	assert(j2 and j2.kind == "quests" and j2.group and j2.eliteStep == "Ve'han's Fall", "a quest's, with a group")
	C.Quest, L.QuestChain, C.Npc, C.Instance = savedQuest, savedChain, savedNpc, savedInst
	BP.ClearChainCache()
end
-- A quest handed in inside a dungeon (Holy Bologna, to the Lorekeeper in
-- Dire Maul's library) is a dungeon's too.
do
	local L, C = Polestar.Lookup, Polestar.Codex
	local savedQuest, savedChain, savedNpc, savedInst = C.Quest, L.QuestChain, C.Npc, C.Instance
	local bologna = { id = 7300, title = "Holy Bologna", start = { item = {} }, ["end"] = { npc = { 972 } }, objectives = {} }
	C.Quest = function(id) if id == 7300 then return bologna end return savedQuest(id) end
	C.Npc = function(id) if id == 972 then return { name = "Lorekeeper Lydros", instance = "dm" } end return savedNpc(id) end
	C.Instance = function(k) if k == "dm" then return { key = "dm", name = "Dire Maul", kind = "dungeon" } end return savedInst(k) end
	L.QuestChain = function(q) if q == 7300 then return { bologna } end return savedChain(q) end
	BP.ClearChainCache()
	local _, _, f = BP.ChainSeconds(7300)
	assert(f.dungeon and f.dungeon.name == "Dire Maul" and f.dungeon.id == 7300, "turned in inside Dire Maul")
	C.Quest, L.QuestChain, C.Npc, C.Instance = savedQuest, savedChain, savedNpc, savedInst
	BP.ClearChainCache()
end
print("chain dungeon and elite steps ok")

-- The Quests tab: quest rewards you'd gain from, one entry per quest (its
-- rewards best first), rated; filtered to solo or free, sorted three ways.
do
	local rows = {
		[1] = { { type = "quest", label = "Work Well Done", src = { quest = 10 } } },
		[2] = { { type = "quest", label = "Work Well Done", src = { quest = 10 } } },
		[3] = { { type = "quest", label = "Saving Sharpbeak", src = { quest = 11 } }, { type = "drop", src = { npc = 5 } } },
		[4] = { { type = "quest", label = "Small one", src = { quest = 12 } } },
		[5] = { { type = "quest", label = "In Dreams", src = { quest = 13 } } },
	}
	local judged = {
		[10] = { kind = "quests", seconds = 7200, gold = 0, group = true, eliteStep = "Ve'han's Fall" },
		[11] = { kind = "dungeons", seconds = 5400, gold = 0, dungeonStep = { key = "zf", name = "Zul'Farrak", quest = "Nekrum's Medallion" } },
		[12] = { kind = "quests", seconds = 600, gold = 0 },
		[13] = { kind = "quests", seconds = 1800, gold = 50000 },
	}
	local gainBy = { [1] = 17, [2] = 5, [3] = 10.5, [4] = 0, [5] = 29 }
	local list = BP.QuestUpgradesFrom({
		groups = { finger = { quests = { { id = 1 }, { id = 2 }, { id = 5 } } }, trinket = { quests = { { id = 3 }, { id = 4 } } } },
		need = { finger = 2, trinket = 2 },
		slotGroups = { finger1 = { "finger" }, trinket1 = { "trinket" } },
		skip = function() return false end,
		rows = function(id) return rows[id] end,
		judge = function(row) return row.type == "quest" and judged[row.src.quest] or nil end,
		gain = function(id) return { value = gainBy[id], gainPct = 10 } end,
	})
	assert(#list == 3, "three quests: one with two rewards, the no-gain one left out: " .. #list)
	assert(list[1].quest == 13 and list[1].gain == 29, "most gain first")
	local ww
	for _, en in ipairs(list) do if en.quest == 10 then ww = en end end
	assert(#ww.items == 2 and ww.items[1].id == 1 and ww.items[2].id == 2, "one entry per quest, its rewards best first")
	local Q = BP.QuestsView
	assert(Q.Solo({ kind = "quests" }) and not Q.Solo(ww) and not Q.Solo(list[2]), "elite or dungeon chains aren't solo")
	Q.state.solo, Q.state.free, Q.state.sort = true, false, "gain"
	local shown = Q.List(list)
	assert(#shown == 1 and shown[1].quest == 13, "solo: only In Dreams")
	Q.state.solo, Q.state.free = false, true
	assert(#Q.List(list) == 2, "no gold: In Dreams' 5 gold out")
	Q.state.free, Q.state.sort = false, "quick"
	assert(Q.List(list)[1].quest == 13, "quickest first: In Dreams' half hour")
	Q.state.sort = "hour"
	assert(Q.List(list)[1].quest == 13, "gain per hour: 29 in half an hour")
	local chips = {}
	for _, c in ipairs(Q.Chips(list[2])) do chips[#chips + 1] = c.text end
	local text = table.concat(chips, " | ")
	assert(text:find("Dungeon: Zul'Farrak (Nekrum's Medallion)", 1, true) or text:find("Elite: Ve'han's Fall", 1, true), "the step that needs a group, by name: " .. text)
	Q.state.sort = "gain"
end
-- The same reward from quests for each standing: only the quickest is listed.
do
	local list = BP.QuestUpgradesFrom({
		groups = { finger = { quests = { { id = 9 } } } },
		need = { finger = 1 },
		slotGroups = { finger1 = { "finger" } },
		skip = function() return false end,
		rows = function() return { { type = "quest", label = "Armaments - Exalted", src = { quest = 21 } }, { type = "quest", label = "Armaments - Friend", src = { quest = 20 } } } end,
		judge = function(row) return { kind = "quests", seconds = row.src.quest == 20 and 36000 or 374400, gold = 0 } end,
		gain = function() return { value = 22 } end,
	})
	assert(#list == 1 and list[1].quest == 20, "only the Friendly one: " .. #list)
end
print("quest upgrades ok")
-- Landing in a zone: the chains for an upgrade whose next step is here, how
-- far along they are and what they still take.
do
	local Z = BP.Zone
	local savedPlan, savedSteps, savedMap = BP.LastPlan, BP.ChainSteps, C_Map.GetBestMapForUnit
	BP.LastPlan = { quests = {
		{ quest = 2994, title = "Saving Sharpbeak", seconds = 5400, kind = "dungeons", dungeonStep = { name = "Zul'Farrak", quest = "Nekrum's Medallion" },
			items = { { id = 7001, slot = "Trinket", gain = 10.5, gainPct = 30 } } },
		{ quest = 93848, title = "Work Well Done", seconds = 7200, kind = "quests", items = { { id = 7002, slot = "Ring", gain = 17 } } },
		{ quest = 5000, title = "Taken here", seconds = 600, kind = "quests", items = { { id = 7003, slot = "Neck", gain = 5 } } },
	} }
	BP.ChainSteps = function(q)
		if q == 2994 then
			return { total = 7, done = 4, step = 5, steps = { [5] = { title = "The Divination", stop = { name = "Thadius Grimshade", map = 1419, x = 66, y = 19 } } } }
		elseif q == 93848 then
			return { total = 18, done = 0, step = 1, steps = { [1] = { title = "The Dying God", stop = { name = "Velician", map = 1952 } } } }
		end
		return { total = 1, done = 0, step = 1, steps = { [1] = { title = "Taken here", stop = { map = 1419 } } } }
	end
	Z.Clear()
	local here = Z.ChainsHere(1419, { [5000] = true })
	assert(#here == 1 and here[1].quest == 2994, "Sharpbeak's next step is in the Blasted Lands; the zone list's own quest is left out")
	local text = Z.ChainText(here[1])
	assert(text:find("4 of 7 done", 1, true) and text:find("next The Divination", 1, true) and text:find("Dungeon: Zul'Farrak", 1, true), text)
	BP.LastPlan, BP.ChainSteps = savedPlan, savedSteps
	C_Map.GetBestMapForUnit = savedMap
	Z.Clear()
end
print("chains here ok")
-- The yardstick is the best you hold for the slot, worn or not: a Holy plan
-- while you quest in Shadow gear measures staves against Redemption in your
-- bags, not the Shadow staff in your hands.
do
	local savedBags, savedInv, savedGain = BP.Moments.BagCounts, GetInventoryItemID, ForeverLevelingBiS_API.GetGain
	BP.Moments.BagCounts = function() return { [1002] = 1 } end -- the better head, in your bags
	GetInventoryItemID = function() return nil end
	ForeverLevelingBiS_API.GetGain = function() return 37 end -- over the bare slot worn
	local got
	BP.Optimize(function() end, function(p) got = p end)
	for _ = 1, 400 do
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
		if got then break end
	end
	assert(got, "the run finished")
	local head
	for _, sl in ipairs(BP.SLOTS) do if sl.key == "head" then head = sl end end
	local t = { slot = head }
	BP._gains(t, 1001)
	assert(t.gain and t.gain < 0 and t.have, "the head in your bags beats it: no gain, " .. tostring(t.gain))
	BP.Moments.BagCounts, GetInventoryItemID, ForeverLevelingBiS_API.GetGain = savedBags, savedInv, savedGain
end
print("owned yardstick ok")

-- The Quests tab in sections: the open world first (next step outside), then
-- each dungeon with the quests to pick up before you go in.
do
	local Q = BP.QuestsView
	local savedSteps, savedStep = BP.ChainSteps, BP.StepDungeon
	BP.ChainSteps = function(q)
		if q == 1 then return { total = 29, done = 9, step = 10, steps = { [10] = { id = 8945, title = "Dead Man's Plea", state = "open", stop = { name = "Anthion Harmon", map = 1423 } } } } end
		if q == 2 then return { total = 7, done = 3, step = 4, steps = { [4] = { id = 2991, title = "Nekrum's Medallion", state = "log" } } } end
		return nil
	end
	BP.StepDungeon = function(id)
		if id == 8945 then return { key = "strat", name = "Stratholme" } end
		if id == 2991 then return { key = "zf", name = "Zul'Farrak" } end
	end
	local out = Q.Sections({
		{ quest = 1, title = "Anthion's Parting Words", items = {} },
		{ quest = 3, title = "Holy Bologna", items = {} },
		{ quest = 2, title = "Saving Sharpbeak", items = {} },
	})
	assert(out[1].kind == "head" and out[1].text == "Open world" and out[2].en.quest == 3, "the open world first")
	assert(out[3].text == "In Stratholme" and out[4].nx.title == "Dead Man's Plea" and out[4].nx.state == "open", "Stratholme: take Dead Man's Plea first")
	assert(out[5].text == "In Zul'Farrak" and out[5].sub:find("1 of 1 ready", 1, true), "Zul'Farrak: the medallion quest is held")
	BP.ChainSteps, BP.StepDungeon = savedSteps, savedStep
end
print("quest sections ok")

-- Forever.lua's corrections: elite quests the data doesn't mark (Ve'han's
-- Fall), and the standing the Armaments of Battle name in their title.
do
	assert(BP.QuestElite(92833) and BP.QuestElite(92169), "Ve'han's Fall and Paying Back the Pact need a group")
	assert(not BP.QuestElite(999999), "an ordinary quest doesn't")
	local oldInfo = GetFactionInfoByID
	GetFactionInfoByID = function(id) if id == 529 then return "Argent Dawn", "", 4, 0, 3000, 1200 end end -- Neutral
	local needs = BP.RepGates.QuestGates({ id = 9221, start = {}, ["end"] = {} })
	GetFactionInfoByID = oldInfo
	local ad
	for _, n in ipairs(needs) do if n.faction == 529 then ad = n end end
	assert(ad and ad.standing == 5, "Friend of the Dawn wants Friendly with the Argent Dawn")
	local Q = BP.QuestsView
	assert(not Q.Solo({ kind = "quests", rough = "Superior Armaments of Battle" }), "an item from nowhere known is no solo errand")
	local text = {}
	for _, c in ipairs(Q.Chips({ kind = "quests", seconds = 600, rough = "Superior Armaments of Battle" })) do text[#text + 1] = c.text end
	assert(table.concat(text, "|"):find("source unknown", 1, true), "and says so")
	-- An escort on the way: said, with its NPC maybe busy.
	text = {}
	for _, c in ipairs(Q.Chips({ kind = "quests", seconds = 600, escortStep = "In Dreams", escortId = 999999 })) do text[#text + 1] = c.text end
	assert(table.concat(text, "|"):find("Escort: In Dreams, may be busy", 1, true), "an escort step: " .. table.concat(text, "|"))
end
print("forever corrections ok")

-- The yardstick for weapons is your hands: an off-hand with your best
-- one-hander against your best two-hander (Redemption in your bags).
do
	local IDB = Polestar.ItemDB
	local savedGet, savedBags, savedInv = IDB.Get, BP.Moments.BagCounts, GetInventoryItemID
	local recs = {
		[8001] = { inv = 17, req = 56, class = 2, subclass = 10 }, -- Redemption, a staff
		[8002] = { inv = 23, req = 55, class = 4, subclass = 0 },  -- an off-hand
		[8003] = { inv = 17, req = 55, class = 2, subclass = 10 }, -- a slightly better staff
	}
	IDB.Get = function(id) return recs[id] or savedGet(id) end
	BP.Moments.BagCounts = function() return { [8001] = 1 } end
	GetInventoryItemID = function() return nil end
	BP.ForgetOwned()
	local score = { [8001] = 154, [8002] = 40, [8003] = 162 }
	local cand, ref = BP.OwnedCompare(8002, function(id) return score[id] end)
	assert(ref == 154 and cand == 40, "an off-hand alone is 40 against Redemption's 154: no upgrade")
	cand, ref = BP.OwnedCompare(8003, function(id) return score[id] end)
	assert(cand - ref == 8, "the better staff is 8 over Redemption")
	IDB.Get, BP.Moments.BagCounts, GetInventoryItemID = savedGet, savedBags, savedInv
	BP.ForgetOwned()
end
print("owned weapons ok")
-- Dungeons in wings: Stratholme's bosses by side, the Baron's undead side
-- apart from Balnazzar's living side; a boss no wing lists goes last.
do
	local J = BP.Journal
	local w = J.Wings({ bosses = {
		{ name = "Baron Rivendare", npc = 10440 }, { name = "Balnazzar", npc = 10813 },
		{ name = "Ramstein the Gorger", npc = 10439 }, { name = "Someone new", npc = 999999 },
	} })
	assert(w and #w == 3, "two sides and the rest")
	assert(w[1].wing[2] == "Living side" and w[1].bosses[1].name == "Balnazzar", "the living side first")
	assert(w[2].wing[2] == "Undead side" and #w[2].bosses == 2, "the Baron and Ramstein together")
	assert(w[3].wing == nil and w[3].bosses[1].name == "Someone new", "a boss no wing lists, last")
	assert(J.Wings({ bosses = { { name = "Edwin VanCleef", npc = 639 } } }) == nil, "a dungeon without wings stays as it was")
end
print("dungeon wings ok")
-- A gain says its points first: a weak worn ring makes any ring a big
-- percent. Narrow columns keep the percent alone.
do
	assert(BP.GainText({ gainPct = 64, value = 7.8 }) == "+7.8 · 64%", BP.GainText({ gainPct = 64, value = 7.8 }))
	assert(BP.GainText({ gainPct = 64, value = 7.8 }, true) == "+64%", "compact")
	assert(BP.GainText({ newSlot = true, value = 12 }) == "+12.0 · new", "a new slot, with its points")
	assert(BP.GainText({ gainPct = 285, value = 140 }) == "+140 · 285%", "big gains in whole points")
end
print("gain text ok")

-- A drop worse than what your plan goes for in that slot: below your plan
-- (rings: both slots' picks must beat it).
do
	local M = BP.Moments
	local IDB = Polestar.ItemDB
	local savedGet, savedPlan, savedScore = IDB.Get, BP.LastPlan, BP.SpecScore
	IDB.Get = function(id) if id == 9001 or id == 9002 or id == 9003 then return { inv = 11 } end return savedGet(id) end
	BP.SpecScore = function(id) return ({ [9001] = 20.1, [9002] = 41.3, [9003] = 27.4 })[id] end
	local ring1, ring2
	for _, sl in ipairs(BP.SLOTS) do if sl.key == "finger1" then ring1 = sl elseif sl.key == "finger2" then ring2 = sl end end
	BP.LastPlan = { lines = { {} }, slots = {
		{ slot = ring1, pick = { id = 9002, score = 41.3 } },
		{ slot = ring2, pick = { id = 9003, score = 27.4 } },
	} }
	assert(M.BelowPlan(9001) == 9003, "Seal of Rivendare is below both ring picks: the weaker named")
	BP.LastPlan.slots[2].pick = nil
	assert(M.BelowPlan(9001) == nil, "a ring slot with no pick: worth it")
	IDB.Get, BP.LastPlan, BP.SpecScore = savedGet, savedPlan, savedScore
end
print("below plan ok")
-- A boss's drops past the Codex's 30 (Ramstein's Animated Chain Necklace,
-- chance unknown), and items a pick's quest asks for: not "below your plan".
do
	local J, M = BP.Journal, BP.Moments
	local boss = { name = "Ramstein the Gorger", npc = 10439, items = { 1, 2 } }
	assert(#J.BossItems(boss) >= 2, "the Codex's own list")
	local C = Polestar.Codex
	local savedQ, savedPlan = C.Quest, BP.LastPlan
	C.Quest = function(id) if id == 8952 then return { id = 8952, objectives = { { type = "item", id = 16922, count = 1 } } } end return savedQ(id) end
	BP.LastPlan = { lines = { {} }, slots = { { slot = BP.SLOTS[9], pick = { id = 22408, score = 80 },
		src = { row = { type = "quest", src = { quest = 8952 } } } } } }
	assert(M.NeededFor(16922) == 22408, "the Devout Skirt leads to the Virtuous Skirt")
	assert(M.BelowPlan(16922) == nil, "so it isn't below the plan")
	C.Quest, BP.LastPlan = savedQ, savedPlan
end
print("boss items and hand-ins ok")
-- A pick's base in your bags (the Devout Crown, for the Virtuous Crown): no
-- drop left, only the quest; the Gear tab counts the slot done but the upgrade.
do
	local M, C, IDB, S = BP.Moments, Polestar.Codex, Polestar.ItemDB, BP.Sets
	local CROWN, ROBE, VCROWN, VROBE = 16693, 16690, 226773, 226776
	local savedQ, savedGet, savedHave, savedPlan = C.Quest, IDB.Get, S.Have, BP.LastPlan
	local inv = { [CROWN] = 1, [VCROWN] = 1, [ROBE] = 5, [VROBE] = 5 }
	IDB.Get = function(id) if inv[id] then return { inv = inv[id] } end return savedGet(id) end
	C.Quest = function(id) if id == 84199 then return { id = 84199, objectives = {
		{ type = "item", id = CROWN, count = 1 }, { type = "item", id = ROBE, count = 1 } } } end return savedQ(id) end
	local held = {}
	S.Have = function(id) return held[id] or false end
	local head, chest
	for _, sl in ipairs(BP.SLOTS) do if sl.key == "head" then head = sl elseif sl.key == "chest" then chest = sl end end
	local q = { row = { type = "quest", src = { quest = 84199 } } }
	local plan = { lines = { {} }, slots = {
		{ slot = head, pick = { id = VCROWN, score = 60 }, src = q, top = { VCROWN }, topScore = { 60 } },
		{ slot = chest, pick = { id = VROBE, score = 63 }, src = q, top = { VROBE }, topScore = { 63 } },
	} }
	BP.LastPlan = plan
	assert(M.NeededFor(ROBE) == VROBE and M.NeededFor(CROWN) == VCROWN, "one quest, two picks: each piece to its own slot's")
	assert(M.BaseInHand(VCROWN) == nil and M.StillNeeded(CROWN) == VCROWN, "no Crown yet: Gandling's drop is still for the plan")
	local sig = M.HeldSig()
	held[CROWN] = true
	local base, missing = M.BaseInHand(VCROWN)
	assert(base == CROWN and #missing == 1 and missing[1] == ROBE, "the Crown in hand; the quest also takes the Robe")
	assert(M.StillNeeded(CROWN) == nil and M.NeededFor(CROWN) == VCROWN, "no run is for the Crown now, though it's still the hand-in")
	assert(M.HeldSig() ~= sig, "a loot changes what's held")
	assert(not BP.Journal.ForPlan({ id = CROWN }) and BP.Journal.ForPlan({ id = ROBE }), "the Here tab: the Robe still a plan drop, the Crown not")
	local V = BP.BisView
	if V and V._slotView then
		local v = V._slotView(plan, "head")
		assert(v.base == CROWN and v.finished and not v.done, "the head: done but the upgrade")
		assert(V._slotView(plan, "chest").base == nil, "the chest: no Robe, nothing done")
		if BiSPathFrame then
			BP.Toggle("bis")
			local ok, err = pcall(V.Render)
			assert(ok, "the Gear tab draws a base-in-hand slot: " .. tostring(err))
			assert(V.ui.rows.head.done and V.ui.rows.head.fan[1].item == VCROWN and V.ui.rows.head.fan[1].base == CROWN, "a framed slot, and the Virtuous Crown still shown with its base")
			assert(V.ui.rows.head.worn.held, "blue: a lower-rank piece in your bags or bank")
			assert(V.ui.sub:GetText():find("waiting on an upgrade quest", 1, true), "the count says so")
		end
	end
	held[ROBE] = true
	assert(#select(2, M.BaseInHand(VCROWN)) == 0, "both pieces: nothing else to get")
	C.Quest, IDB.Get, S.Have, BP.LastPlan = savedQ, savedGet, savedHave, savedPlan
end
print("base in hand ok")

-- Link in chat: into the open chat box, else a new one with the link; the
-- link built without the game's has no trailing empty fields.
do
	local savedUtil, savedInfo = ChatFrameUtil, C_Item and C_Item.GetItemInfo
	local inserted, opened
	ChatFrameUtil = { InsertLink = function(l) inserted = l; return true end, OpenChat = function(l) opened = l end }
	if C_Item then C_Item.GetItemInfo = function() return nil end end
	assert(BP.LinkInChat(6948) and inserted:find("|Hitem:6948|h[", 1, true), "into the open chat box: " .. tostring(inserted))
	ChatFrameUtil.InsertLink = function() return false end
	assert(BP.LinkInChat(6948) and opened:find("|Hitem:6948|h", 1, true), "no chat box open: a new one")
	assert(BP.LinkInChat(nil) == false, "no item, nothing")
	ChatFrameUtil = savedUtil
	if C_Item then C_Item.GetItemInfo = savedInfo end
end
print("link in chat ok")

-- Currencies in the Checklist: Pix Xizzix's Reals added up for the plan's
-- picks (Wowhead's prices until his window is read), against what you hold.
do
	local row = { type = "vendor", label = "Pix Xizzix", zone = "Stranglethorn Vale", map = 1434, x = 28.45, y = 75.84, src = { type = "vendor", npc = 227853 } }
	local id, n, guess = BP.CurrencyNeed(row, 272439)
	assert(id == 226404 and n == 125 and guess == false, "Serenity Field: 125 Reals")
	assert(BP.CurrencyNeed({ type = "vendor", src = { npc = 1 } }, 272439) == nil, "another vendor: gold")
	local plan = { target = 60, slots = {
		{ slot = { key = "trinket1", label = "Trinket" }, pick = { id = 272439 }, src = { kind = "vendors", seconds = 60, row = row } },
		{ slot = { key = "back", label = "Back" }, pick = { id = 272413 }, src = { kind = "vendors", seconds = 60, row = row } },
	} }
	BP.ClearChecklist()
	local data = BP.Checklist(plan)
	local cur = data.currencies[1]
	assert(cur and cur.total == 200 and #cur.items == 2 and cur.vendor == "Pix Xizzix", "200 Reals for the plan, at Pix")
	local oldPlan = BP.LastPlan
	BP.LastPlan = plan
	BP.ClearChecklist()
	if BiSPathFrame then
		BP.Toggle("guide")
		BP.Toggle("guide")
	end
	BP.LastPlan = oldPlan
	BP.ClearChecklist()
end
print("currencies ok")
-- Two picks through one chain (the Virtuous Crown and Robe, both through
-- Three Kings of Flame): its Hallowed Brazier is bought once, not twice; one
-- pick's own two buys of a thing still add up.
do
	local savedDef = BP.GuideDef
	local chain = { steps = {
		{ goals = { { t = "buy", item = 22014, itemName = "Hallowed Brazier", count = 1 } } },
		{ goals = { { t = "buy", item = 12810, itemName = "Enchanted Leather", count = 2 } } },
		{ goals = { { t = "buy", item = 12810, itemName = "Enchanted Leather", count = 3 } } },
	} }
	BP.GuideDef = function() return chain end
	local row = { type = "quest", src = { quest = 84199 } }
	local plan = { target = 60, slots = {
		{ slot = { key = "head", label = "Head" }, pick = { id = 226773 }, src = { kind = "quests", seconds = 60, row = row } },
		{ slot = { key = "chest", label = "Chest" }, pick = { id = 226776 }, src = { kind = "quests", seconds = 60, row = row } },
	} }
	BP.ClearChecklist()
	local data = BP.Checklist(plan)
	local n = {}
	for _, m in ipairs(data.materials) do n[m.item] = m.count end
	assert(n[22014] == 1, "one Hallowed Brazier for both picks, not " .. tostring(n[22014]))
	assert(n[12810] == 5, "one pick's two buys add up: " .. tostring(n[12810]))
	BP.GuideDef = savedDef
	BP.ClearChecklist()
end
print("shared buys ok")
-- Looks: chosen on the Settings tab, shown after a reload (the session keeps
-- the one it started with); each has its own colours and band.
do
	local saved = BiSPathDB.look
	local before = BP.Look().key
	local ar, ag, ab = BP.Color("accent")
	BP.SetLook("verdant")
	assert(BP.ChosenLook() == "verdant" and BP.Look().key == before, "chosen, but this session keeps its look")
	local r1 = BP.Color("accent")
	assert(r1 == ar, "colours don't change mid-session")
	BP._ResetLook()
	assert(BP.Look().key == "verdant", "after a reload: Verdant")
	local vr, vg, vb = BP.Color("accent")
	assert(math.abs(vg - 0xd6 / 255) < 0.01 and (vr ~= ar or vg ~= ag or vb ~= ab), "Verdant's mint accent")
	local band = BP.Band(UIParent)
	assert(band, "a band")
	for _, l in ipairs(BP.LOOKS) do
		if l.band then
			local f = io.open("media/ui/" .. l.band .. ".tga", "rb")
			assert(f, "the " .. l.label .. " band is drawn"); f:close()
		end
		assert(l.palette.accent and l.palette.text and l.palette.panel, l.label .. " has a full palette")
		local lr = BP.Legible(0.64, 0.21, 0.93) -- an epic purple
		assert(lr, "readable colours in " .. l.label)
	end
	BP.SetLook("nonsense")
	assert(BP.ChosenLook() == "dusk", "an unknown look: Dusk")
	-- The Settings row: picking a look says to reload.
	local row
	for _, d in ipairs(BP.SETTINGS) do if d.label == "Look" then row = d end end
	assert(row and #row.choices == #BP.Looks() and #BP.Looks() == #BP.LOOKS - 1, "a Look row with every look but Daylight (no Daylight UI)")
	local said
	local oldPrint = BP.Print
	BP.Print = function(m) said = m end
	row.bind[2]("forge"); row.after()
	BP.Print = oldPrint
	assert(BP.ChosenLook() == "forge" and said and said:find("reload", 1, true), "asks for a reload")
	BiSPathDB.look = saved
	BP._ResetLook()
	assert(BP.Look().key == (saved or "dusk"), "back as it was")
end
print("looks ok")
-- The Daylight look: only with Daylight UI loaded, its colours, font and
-- shell read from its API; without it, a saved Daylight look draws as Dusk.
do
	local saved = BiSPathDB.look
	BiSPathDB.look = "daylight"
	BP._ResetLook()
	assert(BP.Look().key == "dusk" and BP.ChosenLook() == "dusk", "no Daylight UI: Dusk")
	local skinned = 0
	_G.DaylightUI = { API = {
		Colors = function() return { TEXT = { 0.9, 0.9, 0.8 }, LABEL = { 0.7, 0.6, 0.5 }, OFF = { 0.5, 0.5, 0.4 },
			GOOD = { 0.5, 0.8, 0.5 }, WARN = { 0.9, 0.7, 0.3 }, BAD = { 0.9, 0.3, 0.3 } } end,
		CardColors = function() return { window = { 0.05, 0.05, 0.06, 0.9 }, card = { 0.1, 0.1, 0.1, 1 },
			control = { 0.15, 0.15, 0.15, 1 }, sidebar = { 0.04, 0.04, 0.05, 1 } } end,
		Accent = function() return 0.2, 0.6, 1 end,
		Font = function() return "Fonts\\DAYLIGHT.ttf" end,
		Skin = function(f, opts) assert(opts.window, "a window shell"); skinned = skinned + 1; f.dui = true end,
	} }
	BP._ResetLook()
	assert(#BP.Looks() == #BP.LOOKS and BP.Look().key == "daylight" and BP.ChosenLook() == "daylight", "Daylight UI loaded: Daylight")
	BiSPathDB.look = nil
	BP._ResetLook()
	assert(BP.Look().key == "daylight", "never chosen, with Daylight UI: Daylight by default")
	BP.SetLook("dusk")
	BP._ResetLook()
	assert(BiSPathDB.look == "dusk" and BP.Look().key == "dusk", "Dusk chosen stays Dusk")
	BiSPathDB.look = "daylight"
	BP._ResetLook()
	local r, g, b = BP.Color("accent")
	assert(r == 0.2 and g == 0.6 and b == 1, "Daylight UI's accent")
	assert(select(1, BP.Color("text")) == 0.9 and select(1, BP.Color("panelAlt")) == 0.15, "its text and control colours")
	assert(select(1, BP.Color("npc")) and BP.Legible(0.64, 0.21, 0.93), "Dusk's for the rest; readable")
	local fs = UIParent:CreateFontString()
	local font
	fs.SetFont = function(_, f) font = f end
	BP.Font(fs, "body")
	assert(font == "Fonts\\DAYLIGHT.ttf", "Daylight UI's font")
	local f = CreateFrame("Frame", nil, UIParent)
	BP.Shell(f)
	assert(f.dui and f.bpDaylight and skinned == 1, "Daylight UI's window shell")
	local band = BP.Band(UIParent)
	assert(band, "no art band, but a texture to place")
	-- Its Skin failing: the plain ground instead.
	DaylightUI.API.Skin = function() error("boom") end
	local f2 = CreateFrame("Frame", nil, UIParent)
	assert(BP.Shell(f2) and not f2.bpDaylight, "a failing shell falls back")
	_G.DaylightUI = nil
	BiSPathDB.look = saved
	BP._ResetLook()
end
print("daylight look ok")
-- Forever's Tier 1, crafted (Tier1.lua): a set piece's crafted copy by
-- name, its pattern and vendor from Polestar, the reagents off the pattern's
-- tooltip, and the all-in gold for what you lack.
do
	local T = BP.Tier1
	local C, M = Polestar.Codex, Polestar.Materials
	local oldItem, oldRec, oldNpc, oldEach, oldPrice = C.Item, C.RecipeItems, C.Npc, C.Each, M.Price
	local oldTT, oldName, oldCount = C_TooltipInfo, C_Item.GetItemNameByID, GetItemCount
	local NAMES = { [273924] = "Leggings of Conviction", [280915] = "Leggings of Conviction", [280918] = "Halo of Conviction",
		[274030] = "Malleable Essence of Nature", [14342] = "Mooncloth", [14048] = "Bolt of Runecloth", [14341] = "Rune Thread", [273992] = "Pattern: Leggings of Conviction" }
	C.Item = function(id)
		if id == 273924 then return { id = id, name = NAMES[id], quality = 4, sources = { { type = "craft", spell = 1292961, profession = "Tailoring", skill = 300 } } } end
		if id == 273992 then return { id = id, name = NAMES[id], sources = { { type = "vendor", npc = 264797 } } } end
		return oldItem(id)
	end
	C.RecipeItems = function(spell) return spell == 1292961 and { 273992 } or nil end
	C.Npc = function(id) if id == 264797 then return { id = id, name = "Aisarra Nightmeadow" } end return oldNpc(id) end
	C.Each = function(kind, fn) for id, n in pairs(NAMES) do if fn(id, n) == false then return end end end
	C_Item.GetItemNameByID = function(id) return NAMES[id] end
	M.Price = function(id, n) local u = ({ [274030] = 100000, [14342] = 20000, [14048] = 5000 })[id]; return u and u * n or nil end
	GetItemCount = function(id) return ({ [274030] = 2, [14341] = 10 })[id] or 0 end
	local tipAsked = 0
	C_TooltipInfo = { GetItemByID = function(id)
		if id ~= 273992 then return nil end
		tipAsked = tipAsked + 1
		return { lines = { { leftText = "Pattern: Leggings of Conviction" }, { leftText = "Requires Tailoring (300)" },
			{ leftText = "Leggings of Conviction" }, { leftText = "Requires Level 60" },
			{ leftText = "Requires Malleable Essence of Nature (5), Mooncloth (3), Bolt of Runecloth (22), Rune Thread (8)" } } }
	end }
	T._Forget()
	local savedReag = BiSPathDB.reagents
	BiSPathDB.reagents = nil
	assert(T.CraftOf(280915) == 273924 and T.CraftOf(273924) == 273924 and T.CraftOf(280918) == nil, "the crafted copy by name; the head has none")
	local rc = T.Recipe(273924)
	assert(rc.pattern == 273992 and rc.vendor == 264797 and rc.vendorName == "Aisarra Nightmeadow" and rc.profession == "Tailoring", "pattern and vendor from Polestar")
	assert(T._parse({ { leftText = "Requires Tailoring (300)" } }, "Tailoring") == nil, "the skill line isn't reagents")
	local reag = T.Reagents(273924)
	assert(reag and #reag == 4 and reag[1].id == 274030 and reag[1].count == 5 and reag[3].id == 14048 and reag[3].count == 22, "reagents off the pattern's tooltip")
	assert(BiSPathDB.reagents[1292961] == reag, "kept for next session")
	local asked = tipAsked
	T.Reagents(273924)
	assert(tipAsked == asked, "kept: the tooltip isn't read again")
	local oldHave = BP.Sets.Have
	BP.Sets.Have = function() return false end
	local plan = T.Plan({ items = { 280915, 280918 }, kind = "raid" })
	assert(#plan.pieces == 1 and plan.pieces[1].craft == 273924 and not plan.pieces[1].have, "one piece to craft")
	assert(plan.mats[1].id == 274030 and plan.mats[1].need == 5 and plan.mats[1].have == 2 and plan.mats[1].buy == 3 and plan.mats[1].gold == 300000, "the essence first: 3 to buy")
	local thread
	for _, m in ipairs(plan.mats) do if m.id == 14341 then thread = m end end
	assert(thread.buy == 0 and thread.gold == 0, "enough Rune Thread")
	-- Essence 3 x 10g, Mooncloth 3 x 2g, Bolts 22 x 50s; the pattern unpriced (its vendor not opened).
	assert(plan.gold == 300000 + 60000 + 110000 and plan.unpriced == 1 and #plan.patterns == 1, "all in: " .. plan.gold)
	assert(plan.profession == "Tailoring" and plan.skill == 300, "Tailoring 300")
	-- The pattern's price once its vendor's window was read.
	local acct = BP.Account()
	acct.merchants = acct.merchants or {}
	local oldShop = acct.merchants[264797]
	acct.merchants[264797] = { [273992] = { gold = 500000 } }
	plan = T.Plan({ items = { 280915, 280918 }, kind = "raid" })
	assert(plan.gold == 470000 + 500000 and plan.unpriced == 0, "with the pattern's 50g")
	-- The Sets view draws it: chips for the materials and pattern, a row a piece.
	BP.Toggle("sets")
	local okD, yEnd = pcall(BP.Journal.DrawCraftPlan, plan, 0)
	assert(okD and type(yEnd) == "number" and yEnd > 100, "the craft card draws: " .. tostring(yEnd))
	BP.Journal.state.kind = "plan"
	-- The plan's own cost for the crafted piece uses the same reagents.
	local r = BP.Reagents(273924)
	assert(r and #r == 4 and r[1].item == 274030 and r[1].count == 5, "BP.Reagents knows Tier 1")
	-- Yours already: nothing to buy.
	BP.Sets.Have = function(id) return id == 280915 end
	plan = T.Plan({ items = { 280915, 280918 }, kind = "raid" })
	assert(plan.pieces[1].have and #plan.mats == 0 and plan.gold == 0, "yours: nothing to buy")
	BP.Sets.Have = oldHave
	acct.merchants[264797] = oldShop
	BiSPathDB.reagents = savedReag
	C.Item, C.RecipeItems, C.Npc, C.Each, M.Price = oldItem, oldRec, oldNpc, oldEach, oldPrice
	C_TooltipInfo, C_Item.GetItemNameByID, GetItemCount = oldTT, oldName, oldCount
	T._Forget()
end
print("tier 1 crafting ok")
-- /bpath why <slot>: the slot's candidates with their set bonus share.
do
	BP.ClearCache()
	ENV.drive(BP)
	SlashCmdList.BISPATH("why head")
	local w = BiSPathChar.whyCheck
	assert(w and #w.lines >= 2 and w.lines[1]:find("^Head", 1) and w.lines[2]:find("set bonus", 1, true), "why head: " .. tostring(w and w.lines[1]))
	SlashCmdList.BISPATH("why")
	local all, heads = BiSPathChar.whyCheck.lines, 0
	for _, l in ipairs(all) do if l:find("^%S.-: pick") then heads = heads + 1 end end
	assert(heads >= 10, "why: every slot (" .. heads .. ")")
	SlashCmdList.BISPATH("why nothing")
	assert(BiSPathChar.whyCheck.lines[1]:find("No slot", 1, true), "an unknown slot: said so")
end
print("why ok")
-- A pin is what you chose: shown as the pick even when FLBiS's gain says
-- what you wear is as good, and planned even when no source of it is usable.
do
	local S = BP.Settings()
	local oldPins = {}
	for k, v in pairs(S.pins) do oldPins[k] = v end
	S.pins.finger1 = 1005 -- FLBiS's gain: -1
	S.pins.back = 1016    -- a 0.3% world drop: no source BiS Path uses
	BP.ClearCache()
	local p = ENV.drive(BP)
	local ring, back
	for _, e in ipairs(p.slots) do
		if e.slot.key == "finger1" then ring = e elseif e.slot.key == "back" then back = e end
	end
	assert(ring.pick and ring.pick.id == 1005 and ring.why == "pinned", "the pinned ring is the pick")
	assert(not ring.have and not ring.keep, "pinned, not yours: shown to get, not swapped back")
	assert(back.pick and back.pick.id == 1016 and back.why == "pinned", "a pin with no usable source is still planned")
	for k in pairs(S.pins) do S.pins[k] = nil end
	for k, v in pairs(oldPins) do S.pins[k] = v end
	BP.ClearCache(); ENV.drive(BP)
end
print("pins win ok")
-- Weapons: your choice over FLBiS's Weapons box, where the spec can use it.
do
	local s = BP.Settings()
	local wc = BP.WeaponChoices("PRIEST")
	assert(#wc == 2 and wc[1] == "twohand" and wc[2] == "held", "a priest: two-hand or one-hand and off-hand")
	assert(#BP.WeaponChoices("ROGUE") == 1, "a rogue: only dual wield, so no choice")
	assert(BP.WeaponSetup("PRIEST", "holy", "twohand") == "twohand", "unset: FLBiS's")
	s.weaponSetup = "held"
	assert(BP.WeaponSetup("PRIEST", "holy", "twohand") == "held", "set: yours")
	assert(BP.WeaponSetup("WARRIOR", "protection", "shield") == "shield", "a spec that can't use it keeps FLBiS's")
	local got
	BP.Optimize(function() end, function(p) got = p end)
	for _ = 1, 400 do
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
		if got then break end
	end
	assert(got and got.setup == "held" and got.weaponPref == "held", "the plan fills the hands with a one-hander and an off-hand: " .. tostring(got and got.setup))
	local title = BP.SettingsSummary(got)
	assert(not title:find("settings changed", 1, true), "the plan matches")
	s.weaponSetup = nil
	title = BP.SettingsSummary(got)
	assert(title:find("settings changed", 1, true), "back to FLBiS's: Optimize again")
	local _, line = BP.SettingsSummary(got)
	assert(not line:find("1H + off-hand", 1, true), "the summary names a choice only when made")
end
print("weapons ok")
-- A slot back in the plan: you wear its pick, so it's done; looking for an
-- upgrade leaves what you have out and finds a better one at any effort.
do
	local s, FLB = BP.Settings(), ForeverLevelingBiS_API
	local function run()
		BP.ClearCache(); BP.ForgetOwned() -- (gear and gains changed: the game's events do this)
		local got
		BP.Optimize(function() end, function(p) got = p end)
		for _ = 1, 400 do
			for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
			if got then break end
		end
		return got
	end
	local p0 = run()
	local slot
	for _, e in ipairs(p0.slots) do if e.pick and e.alts and #e.alts > 0 and e.slot.inv then slot = e; break end end
	assert(slot, "a slot with a pick and another item")
	local oldInv, oldGain, worn, better = GetInventoryItemID, FLB.GetGain, slot.pick.id, nil
	GetInventoryItemID = function(_, inv) if inv == slot.slot.inv then return worn end return oldInv and oldInv("player", inv) end
	-- (What you wear is the one item the game calls equipped.)
	local oldEq = IsEquippedItem
	IsEquippedItem = function(id) return id == worn end
	-- What you wear: no gain; nothing else beats it, unless `better` (FLBiS's say).
	FLB.GetGain = function(id) if id == worn then return 0 end return id == better and 2 or -1 end
	local function entryOf(p) for _, e in ipairs(p.slots) do if e.slot.key == slot.slot.key then return e end end end
	local had = entryOf(run())
	assert(had.pick and had.pick.id == worn and had.have and not had.chase, "you wear the pick: the slot is done")
	-- Every slot stays on the plan, done ones too: there to right-click.
	BP.Toggle("plan")
	local before = BP.LastPlan
	BP.RunOptimize()
	for _ = 1, 400 do
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
		if BP.LastPlan ~= before then break end
	end
	BP.RefreshPlanView()
	local shown, doneRow = 0, nil
	for _, r in ipairs(BP._PlanRows()) do
		if r:IsShown() then shown = shown + 1; if r.entry and r.entry.slot.key == slot.slot.key then doneRow = r end end
	end
	assert(shown == #BP.LastPlan.slots, "a row per slot: " .. shown .. " of " .. #BP.LastPlan.slots)
	assert(doneRow and doneRow.gain:GetText() == "have", "the done slot, marked have")
	BP.SetChase(slot.slot.key, true)
	local chased = entryOf(run())
	assert(chased.chase and chased.pick == nil, "nothing beats it: no pick, never what you have")
	-- One that FLBiS scores above what you wear (a better item: the upgrade).
	local oldScore = FLB.ScoreItem
	better = slot.alts[1].id
	FLB.ScoreItem = function(id, ...) if id == better then return slot.pick.score + 1 end return oldScore(id, ...) end
	chased = entryOf(run())
	FLB.ScoreItem = oldScore
	assert(chased.pick and chased.pick.id == better and not chased.have, "the upgrade: " .. tostring(chased.pick and chased.pick.id))
	BP.SetChase(slot.slot.key, false)
	assert(s.chase[slot.slot.key] == nil, "stopped")
	better = nil
	assert(entryOf(run()).have, "back to done")
	GetInventoryItemID, FLB.GetGain, IsEquippedItem = oldInv, oldGain, oldEq
	-- The pick in your bags (not worn): yours, nothing to get.
	local oldHave = BP.Have
	BP.Have = function(id) if id == worn then return 1 end return 0 end
	local owned = entryOf(run())
	assert(owned.pick and owned.pick.id == worn and owned.have and owned.inBags, "in your bags: owned, not a pick to get")
	BP.Have = oldHave
	assert(not entryOf(run()).inBags, "not in your bags: a pick to get")
	-- You wear something the plan's best doesn't beat (raid gear with raids
	-- off, say): the row is yours, never the lesser pick.
	local mine = slot.alts[1].id
	GetInventoryItemID = function(_, inv) if inv == slot.slot.inv then return mine end return oldInv and oldInv("player", inv) end
	FLB.GetGain = function(id) if id == mine then return 0 end return -1 end
	local kept = entryOf(run())
	assert(kept.have and kept.keep == mine and kept.pick.id ~= mine, "the row keeps yours: " .. tostring(kept.keep))
	BP.Toggle("plan")
	local before2 = BP.LastPlan
	BP.RunOptimize()
	for _ = 1, 400 do
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
		if BP.LastPlan ~= before2 then break end
	end
	BP.RefreshPlanView()
	local keptRow
	for _, r in ipairs(BP._PlanRows()) do if r:IsShown() and r.entry and r.entry.slot.key == slot.slot.key then keptRow = r end end
	assert(keptRow and keptRow.name:GetText() == BP.ItemName(mine) and not keptRow.pct:IsShown(), "shown: what you have, no pick figures")
	GetInventoryItemID, FLB.GetGain = oldInv, oldGain
end
print("upgrade a done slot ok")
-- The Auction House: a BoE seen there is a buy, its price the gold; one
-- never seen there (no price) is no way. Only with Auction on.
do
	local s, P = BP.Settings(), Polestar
	local oldBind, oldPrice = P.Compat.ItemBinding, P.Materials.Price
	local function run()
		BP.ClearCache()
		local got
		BP.Optimize(function() end, function(p) got = p end)
		for _ = 1, 400 do
			for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
			if got then break end
		end
		return got
	end
	local base = run()
	local slot
	for _, e in ipairs(base.slots) do if e.pick and e.alts and #e.alts > 0 and not e.have then slot = e; break end end
	assert(slot, "a slot with a pick and another item")
	local boe = slot.pick.id
	P.Compat.ItemBinding = function(id) if id == boe then return 2 end return 1 end
	P.Materials.Price = function(item, n) if item == boe then return 50000 * (n or 1) end return oldPrice(item, n) end
	local rows = BP.ItemSources(boe, true)
	assert(rows[#rows].type == "auction" and rows[#rows].price == 50000, "a BoE seen at the Auction House: a buy")
	P.Materials.Price = oldPrice
	local none = BP.ItemSources(boe, true)
	assert(#none == 0 or none[#none].type ~= "auction", "never seen there: no buy")
	P.Materials.Price = function(item, n) if item == boe then return 50000 * (n or 1) end return oldPrice(item, n) end
	-- Everything else off: the Auction House is its only way.
	local oldContent, oldGold = s.content, s.goldBudget
	s.content = { auction = false }
	s.goldBudget = nil
	local function entryOf(p) for _, e in ipairs(p.slots) do if e.slot.key == slot.slot.key then return e end end end
	local off = entryOf(run())
	assert(not (off.pick and off.pick.id == boe and off.src), "Auction off: not a buy")
	s.content = { auction = true }
	local on = entryOf(run())
	assert(on.pick and on.pick.id == boe and on.src and on.src.kind == "auction" and on.src.gold == 50000,
		"Auction on: bought, its price the gold: " .. tostring(on.src and on.src.kind) .. " " .. tostring(on.src and on.src.gold))
	s.content, s.goldBudget = oldContent, oldGold
	P.Compat.ItemBinding, P.Materials.Price = oldBind, oldPrice
	run()
end
print("auction house ok")
-- Optimize keeps you on the Plan tab (it used to jump to the tab you last used).
do
	BP.Toggle("bis"); BP.Toggle("plan")
	assert(BP.Settings().lastTab == "plan", "on the Plan tab")
	local before = BP.LastPlan
	local go = BP._PlanControls().go
	go._scripts.OnClick(go, "LeftButton")
	for _ = 1, 400 do
		for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end
		if BP.LastPlan ~= before then break end
	end
	for _ = 1, 5 do for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end end
	assert(BP.LastPlan ~= before, "a new plan")
	assert(BP.Settings().lastTab == "plan", "still on the Plan tab: " .. tostring(BP.Settings().lastTab))
end
print("optimize stays ok")
-- Tier 0.5 sets belong to their class by name: a Mage's cloth isn't a priest's.
do
	local C = Polestar.Codex
	local oldName = C.Name
	local NAMES = { [9001] = "Virtuous Robe", [9002] = "Sorcerer's Robes", [9003] = "Legplates of Heroism", [9004] = "Ancient Sash" }
	C.Name = function(kind, id) if kind == "item" and NAMES[id] then return NAMES[id] end return oldName and oldName(kind, id) end
	local cls = BP.Sets._t05Class
	assert(cls({ items = { 9001 } }) == "PRIEST", "Virtuous: priest")
	assert(cls({ items = { 9002 } }) == "MAGE", "Sorcerer's: mage")
	assert(cls({ items = { 9003 } }) == "WARRIOR", "Heroism: warrior")
	assert(cls({ items = { 9004 } }) == nil, "no Tier 0.5 word: unknown")
	C.Name = oldName
end
print("t05 class ok")
-- The Tier 0.5 chain from Polestar's guide: each step done, next or later;
-- a quest item flagged when its quest isn't in your log; the other side's
-- steps left out. The Checklist draws it.
do
	local P = Polestar
	local G, K = P.Guides, P.Compat
	local saved = { Get = G.Get, Peek = G.Peek, Unpeek = G.Unpeek, Matches = G.Matches, done = K.IsQuestCompleted, on = K.IsOnQuest,
		bind = K.ItemBinding, count = K.GetItemCount, info = K.GetPlayerInfo, objs = K.GetQuestObjectives }
	local def = { title = "Vestments of the {npc:1}Virtuous", names = { ["npc:1"] = "" }, steps = {
		{ title = "Deliana", only = { factions = { "Alliance" } }, goals = { { t = "accept", quest = 501, title = "An Earnest Proposition", npcName = "Deliana" } } },
		{ title = "Mokvar", only = { factions = { "Horde" } }, goals = { { t = "accept", quest = 502, title = "An Earnest Proposition" } } },
		{ title = "Final Preparations", goals = { { t = "accept", quest = 503, title = "Final Preparations" },
			{ t = "collect", quest = 503, title = "Final Preparations", oi = 1, item = 22138, itemName = "Blackrock Bracer", count = 40, from = "Scarshield Grunt", group = { size = 3 } },
			{ t = "turnin", quest = 503, title = "Final Preparations" } } },
		{ title = "Mea Culpa", goals = { { t = "turnin", quest = 504, title = "Mea Culpa" } } },
		{ title = "Only notes", goals = { { t = "note", text = "nothing to do" } } },
	} }
	G.Get = function(id) if id == "forever/class/priest/dungeon-set-2" then return def end return saved.Get(id) end
	G.Peek = function(id) if id == "forever/class/priest/dungeon-set-2" then return def.steps, false end return nil end
	G.Unpeek = function() end
	G.Matches = function(only, pl) return not (only and only.factions) or only.factions[1] == pl.faction end
	K.GetPlayerInfo = function() return { faction = "Alliance", class = "PRIEST" } end
	K.IsQuestCompleted = function(q) return q == 501 end
	K.IsOnQuest = function() return false end
	K.ItemBinding = function(id) return id == 22138 and 4 or 1 end
	K.GetItemCount = function() return 0 end
	local oldClass = UnitClass
	UnitClass = function() return "Priest", "PRIEST" end
	local c = BP.Sets.Chain()
	assert(c and c.total == 3, "three steps: the Horde one and the notes-only one left out: " .. tostring(c and c.total))
	assert(c.title == "Vestments of the Virtuous", "names in, tokens out: " .. tostring(c.title))
	assert(c.steps[1].state == "done" and c.steps[2].state == "next" and c.steps[3].state == "later", "done, next, later")
	local bracer = c.steps[2].goals[2]
	assert(bracer.need == 40 and bracer.warn and bracer.warn:find("Final Preparations", 1, true), "a quest item off the quest: flagged")
	assert(c.started and not c.finished and c.steps[2].group == 3, "started; a group step")
	-- On the quest, 12 of 40: counted from the log, no flag.
	K.IsOnQuest = function(q) return q == 503 end
	K.GetQuestObjectives = function(q) if q == 503 then return { { numFulfilled = 12, numRequired = 40, finished = false } } end end
	c = BP.Sets.Chain()
	bracer = c.steps[2].goals[2]
	assert(bracer.have == 12 and not bracer.warn and c.steps[2].goals[1].done, "12 of 40, in your log")
	-- A later step done: the ones before it are done too (their items handed in and gone).
	K.IsOnQuest = function() return false end
	K.IsQuestCompleted = function(q) return q == 501 or q == 504 end
	c = BP.Sets.Chain()
	assert(c.steps[2].state == "done" and c.steps[3].state == "done" and c.finished, "Mea Culpa done: Final Preparations done before it")
	K.IsQuestCompleted = function(q) return q == 501 end
	-- The whole Virtuous set yours: the chain is done.
	local oldHaveSet = BP.Sets.HaveT05Set
	BP.Sets.HaveT05Set = function() return true end
	c = BP.Sets.Chain()
	assert(c.finished and c.done == c.total, "every piece yours: the chain done")
	BP.Sets.HaveT05Set = oldHaveSet
	-- The Checklist draws it.
	BP.Toggle("guide")
	assert(pcall(BP.RefreshPlanView))
	G.Get, G.Peek, G.Unpeek, G.Matches = saved.Get, saved.Peek, saved.Unpeek, saved.Matches
	K.IsQuestCompleted, K.IsOnQuest, K.ItemBinding, K.GetItemCount, K.GetPlayerInfo, K.GetQuestObjectives = saved.done, saved.on, saved.bind, saved.count, saved.info, saved.objs
	UnitClass = oldClass
	BP.Toggle("plan")
end
print("t05 chain ok")
-- Enchants: the scrolls in Polestar's catalogue, scored by FLBiS's API through
-- the spell each casts; a worn piece with none says so, with the best to get.
do
	local E = BP.Enchants
	local FLB = ForeverLevelingBiS_API
	local C = Polestar.Codex
	local saved = { each = C.Each, spell = C_Item.GetItemSpell, info = C_Item.GetItemInfo, inst = C_Item.GetItemInfoInstant,
		link = GetInventoryItemLink, score = FLB.GetEnchantScore, price = Polestar.Materials and Polestar.Materials.Price }
	local SCROLLS = { [8001] = "Enchant Chest - Greater Stats", [8002] = "Enchant Chest - Major Intellect",
		[8003] = "Enchant 2H Weapon - Major Spirit", [8004] = "Enchant Weapon - Healing Power", [8005] = "Enchant Shield - Spirit",
		[8006] = "Enchant Gloves - Skinning", [8007] = "Enchant Bracer - Mana Regeneration" }
	local SPELL = { [8001] = 9001, [8002] = 9002, [8003] = 9003, [8004] = 9004, [8005] = 9005, [8006] = 9006, [8007] = 9007 }
	local SCORE = { [9001] = 12, [9002] = 9, [9003] = 7, [9004] = 30, [9005] = 4, [9007] = 6 } -- (Skinning: unpriced)
	C.Each = function(kind, fn) for id, n in pairs(SCROLLS) do fn(id, n, 1, "nosource") end; fn(8100, "Runecloth Bag", 2, nil) end
	C_Item.GetItemSpell = function(id) return "x", SPELL[id] end
	C_Item.GetItemInfo = function(id) return "Item" .. id, nil, 1, 1, (id == 8007) and 61 or 1 end -- the bracer scroll: above your level
	C_Item.GetItemInfoInstant = function(link)
		local id = tonumber(tostring(link):match("item:(%d+)") or link)
		if id == 7001 then return id, nil, nil, "INVTYPE_2HWEAPON" end
		if id == 7002 then return id, nil, nil, "INVTYPE_SHIELD" end
		return id, nil, nil, "INVTYPE_CHEST"
	end
	local seenOff
	FLB.GetEnchantScore = function(_, _, _, _, spell, off) if off then seenOff = true end return SCORE[spell] end
	Polestar.Materials = Polestar.Materials or {}
	Polestar.Materials.Price = function(id) return id == 8001 and 125000 or nil end
	local worn = { [5] = "item:6001:0:0", [16] = "item:7001:1900:0", [17] = nil, [10] = "item:6002:0:0", [9] = "item:6003:0" }
	GetInventoryItemLink = function(_, inv) return worn[inv] end
	E.Reset()
	local cat = E.Catalog()
	assert(#cat == 7, "the seven scrolls, not the bag")
	assert(E.EnchantId("item:7001:1900:0") == 1900 and E.EnchantId("item:6001:0:0") == 0 and E.EnchantId(nil) == 0, "enchant ids")
	local all = E.All({ spec = "holy" })
	local chest = all.chest
	assert(chest.missing and chest.best.id == 8001 and chest.best.price == 125000, "chest: no enchant, Greater Stats best, priced")
	assert(all.mainhand.enchanted and not all.mainhand.missing, "the two-hander is enchanted")
	assert(all.mainhand.best.id == 8004, "a one-hand weapon enchant goes on a two-hander too (and scores best)")
	assert(not all.hands.missing and all.hands.best == nil, "gloves: Skinning can't be priced, so nothing")
	assert(not all.wrist.missing, "the bracer scroll is above your level")
	assert(all.offhand.item == nil and not all.offhand.missing, "an empty off hand: nothing")
	-- A shield: its own enchants, scored for the off hand.
	worn[16], worn[17] = "item:6004:0", "item:7002:0"
	E.Reset()
	all = E.All({ spec = "holy" })
	assert(all.offhand.missing and all.offhand.best.id == 8005 and seenOff, "shield: Shield - Spirit, asked as the off hand")
	-- To get: only on what you keep.
	local plan = { spec = "holy", slots = {
		{ slot = { key = "chest" }, pick = { id = 6001 }, have = true },
		{ slot = { key = "offhand" }, pick = { id = 7099 } } } }
	local list, gold = E.ToGet(plan)
	assert(#list == 1 and list[1].key == "chest" and gold == 125000, "the chest you keep, not the off hand you'll replace")
	-- The Gear tab and the Checklist draw it.
	BP.LastPlan = BP.LastPlan or plan
	BP.Toggle("bis")
	assert(pcall(BP.RefreshPlanView))
	BP.Toggle("guide")
	assert(pcall(BP.RefreshPlanView))
	BP.Toggle("plan")
	C.Each, C_Item.GetItemSpell, C_Item.GetItemInfo, C_Item.GetItemInfoInstant = saved.each, saved.spell, saved.info, saved.inst
	GetInventoryItemLink, FLB.GetEnchantScore = saved.link, saved.score
	if saved.price then Polestar.Materials.Price = saved.price end
	E.Reset()
end
print("enchants ok")
-- Every class, the whole way through: Optimize, each tab drawn, Swap to,
-- Export, the Raids list, the stage strip, the spec chip, set helpers. Nothing
-- errors, and each class gets a plan.
do
	local oldClass = UnitClass
	local S = BP.Settings()
	local oldRaids = S.content.raids
	local CLASSES = { { "Warrior", "WARRIOR" }, { "Paladin", "PALADIN" }, { "Hunter", "HUNTER" }, { "Rogue", "ROGUE" }, { "Priest", "PRIEST" },
		{ "Shaman", "SHAMAN" }, { "Mage", "MAGE" }, { "Warlock", "WARLOCK" }, { "Druid", "DRUID" } }
	for _, c in ipairs(CLASSES) do
		UnitClass = function() return c[1], c[2] end
		for _, raids in ipairs({ false, true }) do
			S.content.raids = raids
			BP.ClearCache(); BP.Journal.ForgetRaids(); BP.Sets.ForgetHeld()
			local okP, p0 = pcall(ENV.drive, BP)
			assert(okP and p0 and p0.slots and #p0.slots > 0, c[2] .. (raids and " raids" or "") .. ": a plan: " .. tostring(p0))
			for _, tab in ipairs({ "plan", "guide", "quests", "dungeons", "raids", "sets", "bis", "settings" }) do
				local ok, err = pcall(BP.Toggle, tab)
				assert(ok, c[2] .. ": the " .. tab .. " tab draws: " .. tostring(err))
			end
			for _, e in ipairs(p0.slots) do
				local ok, err = pcall(BP.BisView.SwapColumns, e)
				assert(ok, c[2] .. ": Swap to for " .. e.slot.key .. ": " .. tostring(err))
			end
			local okX, txt = pcall(BP.Export.Text, p0, { links = true, best = true, done = true })
			assert(okX and type(txt) == "string" and txt:find("^BiS Path"), c[2] .. ": export: " .. tostring(txt))
			local str = BP.Export.String(p0, "Check")
			local d = BP.Export.Parse(str)
			assert(d and d.class == c[2], c[2] .. ": the BiS Path string reads back")
			assert(pcall(BP.Journal.RaidList), c[2] .. ": the Raids list")
			local okL, lad = pcall(BP.Sets.Ladder)
			assert(okL and lad and lad.here, c[2] .. ": the stage strip")
			assert(pcall(BP.SpecSync), c[2] .. ": the spec chip")
			assert(pcall(BP.RefreshHeader), c[2] .. ": the header")
			assert(pcall(BP.Sets.HaveT05Set, c[2]), c[2] .. ": the Tier 0.5 set check")
			assert(pcall(BP.Sets.Chain, c[2]), c[2] .. ": the Tier 0.5 chain")
		end
	end
	UnitClass = oldClass
	S.content.raids = oldRaids
	BP.ClearCache(); BP.Journal.ForgetRaids(); BP.Sets.ForgetHeld()
	ENV.drive(BP)
	BP.Toggle("plan")
	print("every class ok")
end

-- The Quests tab: no reward under 2% of what you wear (+0.5 on a main hand
-- of 88), a slot with nothing in it aside.
do
	local p0 = ENV.drive(BP)
	for _, en in ipairs(p0.quests or {}) do
		for _, it in ipairs(en.items) do
			assert(it.newSlot or it.gainPct == nil or it.gainPct >= 2, "a quest reward under 2%: " .. tostring(it.id) .. " " .. tostring(it.gainPct))
		end
	end
	print("quest floor ok")
end

-- The plan's spec against FLBiS's: a chip when FLBiS can't score it exactly
-- (a spec that's no FLBiS line) or the plan is for another spec; following
-- FLBiS clears it.
do
	local S = BP.Settings()
	local oldMode = S.specMode
	BP.Toggle("plan")
	S.specMode = "pin:shadow" -- an FLBiS line in the stand-in: scored exactly
	local st = BP.SpecSync()
	assert(st and st.want == "shadow" and st.flb == "holy" and st.exact, "Shadow: FLBiS's line 2, exact")
	S.specMode = "pin:discipline" -- no FLBiS line: by weights
	st = BP.SpecSync()
	assert(st and st.want == "discipline" and not st.exact and not st.follows, "Discipline: by weights")
	BP.RefreshHeader()
	assert(BiSPathFrame and BP.RefreshSpecSync, "the header's chip")
	S.specMode = "main"
	st = BP.SpecSync()
	assert(st.follows and st.exact and st.want == "holy", "following FLBiS: its spec, exact")
	local spec1 = BP.AllSpecs()[1]
	assert(spec1.key == "main" and spec1.label == "As FLBiS (Holy)", "the picker says what it follows: " .. tostring(spec1.label))
	S.specMode = oldMode
	print("spec sync ok")
end

-- Forever's raid loot Polestar lacks (Hyjal Summit): asked of FLBiS by link
-- (never a bare number: that would ask the server), planned with Raids on,
-- "next" with Raids off; the raid's loot share and your lockout count.
do
	local FLB = ForeverLevelingBiS_API
	local RL = BP.RaidLoot
	local S = BP.Settings()
	local oldSrc, oldScore, oldInstant, oldRaids = FLB.GetSources, FLB.ScoreItem, GetItemInfoInstant, S.content.raids
	local asked = {}
	FLB.GetSources = function(item)
		assert(type(item) == "string", "asked by link")
		if item == "item:280001" then return { { type = "drop", npc = "Archimonde", npcId = 99999, zone = "Hyjal Summit", zoneId = 1, raid = true } } end
		if item == "item:280002" then return { { type = "drop", npc = "Trash", zone = "Hyjal Summit", raid = nil } } end
		asked[#asked + 1] = item
		return nil
	end
	FLB.ScoreItem = function(id, off, line) if id == 280001 then return 999, false end return oldScore(id, off, line) end
	GetItemInfoInstant = function(id) if id == 280001 then return id, "Armor", "Cloth", "INVTYPE_HEAD", 0, 4, 1 end end
	RL.Reset()
	RL.Ensure()
	assert(RL.Done() and RL.Has(280001) and not RL.Has(280002) and RL.Count() == 1, "the raid drop found, a non-raid one not")
	local rows = BP.ItemSources(280001, true)
	assert(rows[1] and rows[1].src.raidInst and rows[1].src.raidInst.name == "Hyjal Summit", "its rows: Hyjal Summit's boss")
	-- Raids off: next, not the pick.
	S.content.raids = false
	BP.ClearCache()
	local function headOf(p) for _, e in ipairs(p.slots) do if e.slot.key == "head" then return e end end end
	local h = headOf(ENV.drive(BP))
	assert(h.raidNext and h.raidNext[1].id == 280001 and h.raidNext[1].where == "Hyjal Summit", "pre-raid: Hyjal's head is next")
	assert(not (h.pick and h.pick.id == 280001), "not the pick")
	assert(BP.Journal.RaidBiS(280001), "the Raids view badges it Raid BiS")
	assert(h.ref < 999, "raid gear (Raids off) isn't the yardstick for \"of best\": " .. tostring(h.ref))
	-- Raids on: the pick, timed in weeks with DKP's share (1 in 3 of a 10% drop: 30).
	S.content.raids = true
	BP.ClearCache()
	h = headOf(ENV.drive(BP))
	assert(h.pick and h.pick.id == 280001 and h.src.kind == "raids", "Raids on: Hyjal's head is the pick")
	assert(h.src.weeks == 30 and h.src.guessChance, "30 weeks at DKP, the chance a guess: " .. tostring(h.src.weeks))
	S.raidLoot = "mine"
	BP.ClearCache()
	h = headOf(ENV.drive(BP))
	assert(h.src.weeks == 10, "yours when it drops: 10 weeks")
	S.raidLoot = nil
	-- Saved to Hyjal: the pick says so, and the tracker moves on.
	local oldN, oldInfo = GetNumSavedInstances, GetSavedInstanceInfo
	GetNumSavedInstances = function() return 1 end
	GetSavedInstanceInfo = function() return "Hyjal Summit", 1, 3 * 86400, 0, true end
	RL.ReadSaved()
	assert(RL.Saved("Hyjal Summit") and RL.Saved("Hyjal Summit") > 2 * 86400, "saved: about 3 days")
	assert(BP.UIKit.sourceText(h.src):find("saved: resets in 3 d", 1, true), "the pick: saved, resets in 3 d")
	local cur = BP.Tracker.Current()
	assert(not (cur and cur.pick.id == 280001), "the tracker: something you can do this week")
	GetNumSavedInstances, GetSavedInstanceInfo = oldN, oldInfo
	RL.ReadSaved()
	-- The Dungeons tab's Raids view: Hyjal Summit, its boss and the upgrade.
	local J = BP.Journal
	J.ForgetRaids()
	local hy
	for _, e in ipairs(J.RaidList()) do if e.name == "Hyjal Summit" then hy = e end end
	assert(hy and hy.group == "raids" and hy.rec.bosses[1].name == "Archimonde" and hy.rec.bosses[1].items[1] == 280001, "Raids: Hyjal Summit, Archimonde's drop")
	local oldGain = FLB.GetGain
	FLB.GetGain = function(id, ...) if id == 280001 then return 500 end return oldGain(id, ...) end
	local d = J.Drop(280001, 99999)
	FLB.GetGain = oldGain
	assert(d.slot == "Head" and d.fit == "up", "an upgrade for your head: " .. tostring(d.fit))
	BP.Toggle("dungeons")
	J.state.kind, J.state.sel = "raids", "hyjal-summit"
	J.Render()
	assert(J.ui.title:GetText() == "Hyjal Summit", "the view shows it: " .. tostring(J.ui.title:GetText()))
	SlashCmdList.BISPATH("raids")
	-- The Plan's Raid gear step opens the Raids view, on the raid asked for.
	J.state.kind = "plan"
	BP.OpenJournal("raid", "hyjal-summit")
	assert(J.state.kind == "raids" and J.state.sel == "hyjal-summit", "the Raid gear step: Raids, Hyjal Summit")
	BP.OpenJournal("raid")
	assert(J.state.kind == "raids", "the Raid gear step with no raid named: still Raids")
	-- Dungeons, Raids and Sets: the window's own tabs, one page, each its view.
	BP.Toggle("sets"); assert(J.state.kind == "sets", "the Sets tab")
	BP.Toggle("raids"); assert(J.state.kind == "raids", "the Raids tab")
	BP.Toggle("dungeons"); assert(J.state.kind == "plan", "the Dungeons tab: your runs")
	BP.OpenJournal("sets"); assert(J.state.kind == "sets", "opened on Sets from elsewhere: the Sets tab")
	J.state.kind = "plan"
	FLB.GetSources, FLB.ScoreItem, GetItemInfoInstant, S.content.raids = oldSrc, oldScore, oldInstant, oldRaids
	RL.Reset(); RL.Ensure()
	BP.ClearCache(); ENV.drive(BP)
	-- Its stats from the game's tooltip, for a spec FLBiS has no line for
	-- (Shadow while FLBiS is on Holy), scored by that spec's weights.
	local oldTT = C_TooltipInfo
	C_TooltipInfo = { GetItemByID = function(id)
		if id ~= 278888 then return nil end
		return { lines = { { leftText = "Wildweave Pants" }, { leftText = "88 Armor" }, { leftText = "+15 Intellect" }, { leftText = "+22 Stamina" },
			{ leftText = "Equip: Increases damage and healing done by magical spells and effects by up to 27." },
			{ leftText = "Equip: Increases damage done by Shadow spells and effects by up to 10." },
			{ leftText = "Equip: Restores 4 mana per 5 sec." },
			{ leftText = "Equip: Improves your chance to get a critical strike with spells by 1%." } } }
	end }
	local st = RL.Stats(278888)
	assert(st and st.armor == 88 and st.int == 15 and st.sta == 22 and st.sp == 27 and st.spShadow == 10 and st.mp5 == 4 and st.spellCrit == 1 and not st.crit,
		"the tooltip's stats, as Polestar names them")
	local shadowW = { int = 0.26, splpwr = 1, spldmg = 1, shasplpwr = 1, critPct = 13.82 }
	local sc = BP.RoughScore({ inv = 7, stats = st }, shadowW)
	assert(math.abs(sc - (15 * 0.26 + 27 + 10 + 13.82)) < 0.01, "scored by Shadow's weights: " .. sc)
	assert(RL.Stats(1) == nil, "no tooltip yet: nil")
	C_TooltipInfo = oldTT
	-- Forever's raid sets in the Sets view: two Hyjal pieces of one set.
	do
		local oldS, oldI, oldInfo = FLB.GetSources, GetItemInfoInstant, GetItemInfo
		loaded13 = false
		FLB.GetSources = function(item)
			if item == "item:280011" or item == "item:280012" or item == "item:280013" then
				return { { type = "drop", npc = "Archimonde", npcId = 99999, zone = "Hyjal Summit", zoneId = 1, raid = true } }
			end
		end
		GetItemInfoInstant = function(id)
			if id == 280011 then return id, "Armor", "Cloth", "INVTYPE_HEAD", 0, 4, 1 end
			if id == 280012 then return id, "Armor", "Cloth", "INVTYPE_SHOULDER", 0, 4, 1 end
			if id == 280013 and loaded13 then return id, "Armor", "Cloth", "INVTYPE_LEGS", 0, 4, 1 end
		end
		GetItemInfo = function(id)
			if id == 280013 and loaded13 then return "Piece " .. id, "item:" .. id, 4, 70, 60, "Armor", "Cloth", 1, "INVTYPE_LEGS", 0, 0, 4, 1, 0, 0, 7777 end
			if id == 280011 or id == 280012 then return "Piece " .. id, "item:" .. id, 4, 70, 60, "Armor", "Cloth", 1, "INVTYPE_HEAD", 0, 0, 4, 1, 0, 0, 7777 end
			if oldInfo then return oldInfo(id) end
		end
		RL.Reset(); RL.Ensure()
		BP.Journal.ForgetRaids()
		BP.Sets.Forget()
		local built = false
		BP.Sets.Build(function() built = true end)
		for _ = 1, 400 do if built then break end; for _, f in ipairs(frames) do local u = f._scripts.OnUpdate; if u then u(f, 0.016) end end end
		local found
		for _, set in ipairs(BP.Sets.List(true)) do
			for _, id in ipairs(set.items) do if id == 280011 then found = set end end
		end
		assert(found and found.kind == "raid" and #found.items == 2, "Hyjal's set in the Sets view, a raid set of two")
		-- A piece the game hadn't loaded yet (no record then): in the set once it arrives.
		loaded13 = true
		for _, f in ipairs(frames) do
			local h = f._scripts.OnEvent
			if h then pcall(h, f, "GET_ITEM_INFO_RECEIVED", 280013, true) end
		end
		found = nil
		for _, set in ipairs(BP.Sets.List(true)) do
			for _, id in ipairs(set.items) do if id == 280011 then found = set end end
		end
		assert(found and #found.items == 3, "the late piece joins its set: " .. tostring(found and #found.items))
		local why = BP.Sets.Explain()
		assert(#why == 5 and why[1]:find("index built", 1, true) and why[3]:find("7777", 1, true) and BiSPathChar.setsCheck.lines == why,
			"/bpath sets why: what the Sets view knows, kept")
		FLB.GetSources, GetItemInfoInstant, GetItemInfo = oldS, oldI, oldInfo
		BP.Sets.Forget()
	end
	print("forever raids ok")
end

-- Pre-raid (Raids off): each slot's best raid gear as what comes next, never
-- the pick or the BiS; in Swap to's Raids column; gone with Raids on.
do
	local S = BP.Settings()
	local oldRaids = S.content.raids
	S.content.raids = false
	BP.ClearCache()
	local p0 = ENV.drive(BP)
	local head
	for _, e in ipairs(p0.slots) do if e.slot.key == "head" then head = e end end
	assert(head.raidNext and head.raidNext[1].id == 1002 and head.raidNext[1].where == "Molten Core", "the head's raid gear: next, with its raid")
	assert(not (head.pick and head.pick.id == 1002), "not the pick")
	for _, id in ipairs(head.top or {}) do assert(id ~= 1002, "not on the pre-raid BiS list") end
	local inSwap = false
	for _, c in ipairs(head.choices or {}) do if c.id == 1002 and c.kind == "raids" then inSwap = true end end
	assert(inSwap, "in Swap to's Raids column")
	local oldSaved = S.plan
	BP.SavePlan(p0)
	local back
	for _, e in ipairs(BP.RestorePlan().slots) do if e.slot.key == "head" then back = e end end
	assert(back.raidNext and back.raidNext[1].id == 1002, "kept through a /reload")
	S.plan = oldSaved
	S.content.raids = true
	BP.ClearCache()
	for _, e in ipairs(ENV.drive(BP).slots) do assert(not e.raidNext, "Raids on: raid gear is planned, not next") end
	-- Raids on at Low effort: the raid head is better but weeks away. The
	-- right-click menu offers it under "Better options", to pin.
	local oldEffort = S.effort
	S.effort = "low"
	BP.ClearCache()
	local pl = ENV.drive(BP)
	local h2
	for _, e in ipairs(pl.slots) do if e.slot.key == "head" then h2 = e end end
	if h2.pick and h2.pick.id ~= 1002 then
		local found
		for _, c in ipairs(h2.more or {}) do if c.id == 1002 then found = true end end
		assert(found, "the raid head: a better option")
		local items = BP.RowMenuItems(h2)
		local head2, pinIt
		for _, it in ipairs(items) do
			if it.header then
				if head2 then break end
				head2 = it.text == "Better options" or nil
			elseif head2 and it.text:find("1002", 1, true) then
				pinIt = it
				break
			end
		end
		assert(head2, "the menu has Better options")
		assert(pinIt, "the raid head in it")
		local oldRun = BP.RunOptimize
		BP.RunOptimize = function() end
		pinIt.func()
		BP.RunOptimize = oldRun
		assert(S.pins.head == 1002, "picking it pins it")
		S.pins.head = nil
	else
		print("(the raid head fits Low effort here: nothing over it)")
	end
	S.effort = oldEffort
	S.content.raids = oldRaids
	BP.ClearCache(); ENV.drive(BP)
	print("raid next ok")
end

-- A summoned boss (Lord Valthalak): the Tier 0.5 chain to his summon first,
-- unless you hold the Brazier of Beckoning or his Amulet (or the chain is
-- past that step); his drops are for a full group.
do
	local sm = BP.Forever.SUMMONED["Lord Valthalak"]
	assert(sm and sm.step == "Lord Valthalak", "Valthalak is summoned")
	local oldChain, oldCount = BP.Sets.Chain, GetItemCount
	BP.Sets.Chain = function() return { steps = { { title = "Bodley", finished = true }, { title = "Three Kings of Flame" },
		{ title = "Lord Valthalak" } } } end
	GetItemCount = function() return 0 end
	local secs, done, at = BP.Sets.SummonLeft(sm)
	assert(secs > 0 and done == 1 and at == 3, "a step to go before the summon")
	BP.Sets.Chain = function() return { steps = { { title = "Bodley", finished = true }, { title = "Lord Valthalak", finished = true } } } end
	assert(BP.Sets.SummonLeft(sm) == 0, "at the summon: nothing left")
	BP.Sets.Chain = function() return nil end
	assert(BP.Sets.SummonLeft(sm) == sm.guess, "no chain to read: the guess")
	GetItemCount = function(id) return id == 22049 and 1 or 0 end
	assert(BP.Sets.SummonLeft(sm) == 0, "the Brazier in your bags: the summon is yours")
	BP.Sets.Chain, GetItemCount = function() return nil end, function() return 0 end
	local j = BP.JudgeSource({ type = "drop", label = "Lord Valthalak", src = { type = "drop", npc = 16042, chance = 10 } }, 60, BP.Blacklist(), 1, nil)
	if j then
		assert(j.group and j.summonNeed and j.summonNeed.seconds == sm.guess, "his drop waits on the summon, with a group")
		local g = BP.GrindsOf(j)
		local found = false
		for _, x in ipairs(g) do if x.key == "key:summon-valthalak" then found = true end end
		assert(found, "the summon: earned once, like a key")
	end
	BP.Sets.Chain, GetItemCount = oldChain, oldCount
	print("summons ok")
-- A quest soloed at your level (Forever.lua's F.SOLO_QUESTS): no group.
do
	local oldLevel = UnitLevel
	UnitLevel = function() return 60 end
	assert(BP.QuestSolo(3962), "Blazerunner: solo at 60")
	UnitLevel = function() return 50 end
	assert(not BP.QuestSolo(3962), "but not at 50")
	assert(not BP.QuestSolo(1), "another quest: as the data says")
	UnitLevel = oldLevel
	print("solo quests ok")
end
end

-- Export: the plan as plain text in a copy box; links, BiS and done slots
-- as you choose them.
do
	local X = BP.Export
	local p0 = ENV.drive(BP)
	local t = X.Text(p0, { links = false, best = false, done = true })
	assert(t:find("^BiS Path %- "), "a header line")
	assert(not t:find("|c", 1, true) and not t:find("|T", 1, true), "plain: no colours or icons")
	local pick, had
	for _, e in ipairs(p0.slots) do
		if e.pick and not e.have and not pick then pick = e end
		if e.pick and e.have and not had then had = e end
	end
	assert(pick and t:find(BP.ItemName(pick.pick.id), 1, true), "a pick to get, by name")
	local linked = X.Text(p0, { links = true, best = false, done = true })
	assert(linked:find("https://www.wowhead.com/forever/item=" .. pick.pick.id, 1, true), "with its Wowhead link")
	if had then
		local short = X.Text(p0, { links = false, best = false, done = false })
		assert(not short:find(BP.ItemName(had.pick.id) .. " ", 1, true) or had.pick.id == pick.pick.id, "done slots left out")
		assert(t:find("have", 1, true), "done slots say have")
	end
	assert(X.SourceText({ kind = "dungeons", row = { label = "Guard Mol'dar", zone = "Feralas" }, bundle = { name = "Dire Maul" } })
		== "Dungeon: Guard Mol'dar, Dire Maul", "a source in a few words")
	assert(X.Text(nil, {}) and BP.Export.Text({}, {}):find("no plan"), "no plan: says so")
	X.Show()
	assert(BiSPathExport and BiSPathExport:IsShown(), "the copy box opens")
	SlashCmdList.BISPATH("export")
	BiSPathExport:Hide()
	-- The BiS Path string: every slot's item, back the same; Import pins them,
	-- optimizes, and keeps the plan under its name.
	local str = X.String(p0, "My; plan!")
	assert(str:find("^!BP1!") and str:sub(-1) == "!", "a !BP1! string")
	local d = assert(X.Parse("  " .. str .. "\n"), "read back, spaces and all")
	assert(d.name == "My plan", "its name, cleaned")
	local n = 0
	for _, e in ipairs(p0.slots) do
		if e.pick then n = n + 1; assert(d.slots[e.slot.key] and d.slots[e.slot.key].id == e.pick.id, "same item: " .. e.slot.key) end
	end
	assert(d.count == n and d.spec == p0.spec and d.target == p0.target, "every slot, its spec and level")
	assert(not X.Parse("hello"), "not a string: nil")
	assert(not X.Parse("!BP1!n=x;p=!"), "no items: nil")
	local S = BP.Settings()
	local oldPins, oldMode, oldSaved = BP.DataCopy(S.pins), S.specMode, BP.DataCopy(S.savedPlans)
	local other = BP.DataCopy(d); other.class = "WARRIOR"
	local _, myClass = UnitClass("player")
	if myClass ~= "WARRIOR" then assert(not X.Import(other, "all"), "another class: not imported") end
	wipe(S.pins)
	local key, it = next(d.slots)
	d.slots[key].pinned = true
	assert(X.Import(d, "pins"), "imported")
	for k, v in pairs(d.slots) do
		if v.pinned then assert(S.pins[k] == v.id, "its pin: " .. k) else assert(S.pins[k] == nil, "only its pins: " .. k) end
	end
	ENV.drive(BP)
	local kept
	for _, sp in ipairs(BP.SavedPlans()) do if sp.name == "My plan" then kept = sp end end
	assert(kept, "kept under its name")
	assert(X.Import(d, "all"))
	for k, v in pairs(d.slots) do assert(S.pins[k] == v.id, "every slot pinned: " .. k) end
	ENV.drive(BP)
	X.Show("import")
	assert(BiSPathExport:IsShown(), "the paste box opens")
	BiSPathExport:Hide()
	S.pins, S.specMode, S.savedPlans = oldPins, oldMode, oldSaved
	BP.ClearCache(); ENV.drive(BP)
	print("export ok")
end

-- Rep grinds (off by default): gear behind Revered and up, or over 10 hours
-- of reputation, is left out at any effort; on, it's planned.
do
	local S = BP.Settings()
	assert(not S.content.grinds, "Rep grinds start off")
	ENV.drive(BP)
	local LG = BP._longGrind
	assert(LG({ repNeeds = { { faction = 609, standing = 7, seconds = 3600 } } }), "Revered: a grind")
	assert(LG({ repNeeds = { { faction = 529, standing = 6, seconds = 11 * 3600 } } }), "eleven hours: a grind")
	assert(not LG({ repNeeds = { { faction = 529, standing = 6, seconds = 2 * 3600 } } }), "two hours to Honored: not one")
	assert(not LG({}), "no reputation: not one")
	S.content.grinds = true
	ENV.drive(BP)
	assert(not BP._longGrind({ repNeeds = { { standing = 8, seconds = 1e6 } } }), "on: planned")
	S.content.grinds = nil
	ENV.drive(BP)
	print("rep grinds ok")
end

-- Yours already: picked at any effort (Eye of the Beast in your bags beat a
-- quicker trinket), and nothing to get.
do
	BP.ClearSlotEfforts()
	local p0 = ENV.drive(BP)
	local feet
	for _, e in ipairs(p0.slots) do if e.slot.key == "feet" then feet = e end end
	local id = feet and feet.pick and feet.pick.id
	assert(id and feet.src.seconds > 3600, "a feet pick with a long way to get it")
	BP.SetSlotEffort("feet", "low")
	local function feetOf(p) for _, e in ipairs(p.slots) do if e.slot.key == "feet" then return e end end end
	local low = feetOf(ENV.drive(BP))
	assert(not (low.pick and low.pick.id == id), "over Low effort: not the pick")
	local oldCount = GetItemCount
	GetItemCount = function(x) return x == id and 1 or 0 end
	BP.ClearCache()
	local mine = feetOf(ENV.drive(BP))
	assert(mine.pick and mine.pick.id == id and mine.have, "in your bags: picked at Low effort, and had")
	GetItemCount = oldCount
	BP.ClearSlotEfforts(); BP.ClearCache()
	ENV.drive(BP)
	print("owned picks ok")
end

-- The swap list: each source's best (as FLBiS lists them), kept through a
-- /reload, by source on the Gear tab, and a click pins one.
do
	local p0 = ENV.drive(BP)
	local slot
	for _, e in ipairs(p0.slots) do if e.choices and #e.choices >= 2 then slot = e; break end end
	assert(slot, "a slot with a swap list")
	local per = {}
	for _, c in ipairs(slot.choices) do
		per[c.kind] = (per[c.kind] or 0) + 1
		assert(type(c.id) == "number" and type(c.score) == "number", "an item and its score")
	end
	for k, n in pairs(per) do assert(n <= 5, "five a source at most: " .. k) end
	local S = BP.Settings()
	local oldSaved = S.plan
	BP.SavePlan(p0)
	local back
	for _, e in ipairs(BP.RestorePlan().slots) do if e.slot.key == slot.slot.key then back = e end end
	assert(back and back.choices and #back.choices == #slot.choices, "kept through a /reload")
	S.plan = oldSaved
	local V = BP.BisView
	local cols = V.SwapColumns(slot)
	local n = 0
	for _, col in ipairs(cols) do n = n + #col.items end
	assert(n >= #slot.choices and #cols >= 1, "by source, every one (and the wider list past them)")
	for _, c in ipairs(slot.choices) do
		local found = false
		for _, col in ipairs(cols) do for _, x in ipairs(col.items) do if x.id == c.id and x.kind == c.kind then found = true end end end
		assert(found, "the plan's own choices all in Swap to")
	end
	-- A wished random-roll item: scored as the roll on the wish list (FLBiS
	-- keeps it as { id, suffix }), its item string with the bonus list.
	do
		local me = ForeverLevelingBiSDB.chars.Me
		local oldWish = me.wish
		me.wish = { { id = 1005, suffix = 13062 }, { 1004 } }
		BP.WishItems()
		assert(BP.ScoreLink(1005) == "item:1005::::::::::::1:13062", "the wished roll's item string: " .. tostring(BP.ScoreLink(1005)))
		assert(BP.ScoreLink(1004) == 1004, "wished without a roll: its id")
		me.wish = oldWish
		BP.WishItems()
		assert(BP.ScoreLink(1005) == 1005, "off the list: its id again")
	end
	-- A random-roll item (Polestar holds only its armor) is known as one;
	-- one with its own stats isn't, and Forever's raid loot never rolls.
	assert(BP.RollFree({ inv = 9, class = 4, subclass = 1, quality = 3, stats = { armor = 35 } }), "armor only: a random roll")
	assert(not BP.RollFree({ inv = 9, class = 4, subclass = 1, quality = 3, stats = { armor = 35, int = 8 } }), "its own stats: no roll")
	assert(not BP.RollFree({ inv = 0, class = 15, quality = 3, stats = {} }), "not gear: no roll")
	-- The wider list: each source's best ten at most, scored, after a plan this session.
	local wide = BP.SwapWide(slot.slot.key)
	assert(wide, "a wider list once a plan has run")
	local wper = {}
	for _, c in ipairs(wide) do
		wper[c.kind] = (wper[c.kind] or 0) + 1
		assert(type(c.score) == "number" and c.score > 0, "scored")
	end
	for k, m in pairs(wper) do assert(m <= 10, "ten a source at most: " .. k) end
	assert(V.SwapColumns(nil)[1] == nil, "no slot: nothing")
	local want = cols[#cols].items[#cols[#cols].items].id
	local oldRun = BP.RunOptimize
	local ran = false
	BP.RunOptimize = function() ran = true end
	BP.LastPlan = p0
	local from = #frames
	V.ShowSwap(slot.slot.key)
	S.pins[slot.slot.key] = nil
	local clicked = false
	for i = from + 1, #frames do
		local f = frames[i]
		if rawget(f, "item") == want and f._scripts and f._scripts.OnClick and not clicked then
			f._scripts.OnClick(f, "LeftButton"); clicked = true
		end
	end
	assert(clicked and S.pins[slot.slot.key] == want and ran, "a click pins it and optimizes")
	-- The list itself: sources with their items, each with where it comes
	-- from; what you wear isn't offered again. Back: your character.
	local data = V.SwapList(slot.slot.key)
	assert(data and #data.sections >= 1, "the list by source")
	for _, sec in ipairs(data.sections) do
		assert(#sec.items >= 1 and sec.total >= #sec.items, "a source's items, and how many it has")
		for _, it in ipairs(sec.items) do
			assert(it.id ~= (data.worn and data.worn.id), "what you wear: not offered")
			if it.score and data.worn then assert(type(it.delta) == "number", "an upgrade over what you wear") end
		end
	end
	-- Best gain first: the top section is every source's biggest gains over
	-- what you wear, and each source lists its best gain first too.
	for _, sec in ipairs(data.sections) do
		for i = 2, #sec.items do
			local a, b = sec.items[i - 1].delta, sec.items[i].delta
			if a and b then assert(a >= b, "best gain first in " .. sec.kind) end
		end
	end
	local anyGain = false
	for _, sec in ipairs(data.sections) do
		for _, it in ipairs(sec.items) do if (it.delta or 0) > 0 and sec.kind ~= "skipped" then anyGain = true end end
	end
	if anyGain then
		local top = data.sections[1]
		assert(top.kind == "best" and #top.items >= 1 and #top.items <= 8, "Best upgrades on top")
		for _, it in ipairs(top.items) do assert(it.delta > 0 and it.from, "a gain, with its source named") end
		if data.worn and data.worn.score > 0 then assert(type(top.items[1].gainPct) == "number", "the gain as a percent") end
	end
	-- From the Plan tab: a row's right-click menu opens the same list.
	local allItem
	for _, it in ipairs(BP.RowMenuItems(slot)) do if it.text and it.text:find("All options", 1, true) then allItem = it end end
	assert(allItem, "the plan row's menu: All options")
	allItem.func()
	assert(V.ui.detail.list:IsShown(), "All options: the Gear tab's list")
	V.HideSwap()
	V.ShowSwap(slot.slot.key)
	assert(V.ui.detail.list:IsShown(), "Swap to: the list in the middle")
	V.HideSwap()
	assert(not V.ui.detail.list:IsShown(), "Back: your character again")
	S.pins[slot.slot.key] = nil
	BP.RunOptimize = oldRun
	ENV.drive(BP)
	-- Skipped once, pinned later: the pin wins (Don Mauricio's Band stayed
	-- out). And a skipped item shows in Swap to, to bring back.
	local alt = slot.choices[#slot.choices].id
	S.skips[alt] = true
	local cols2 = V.SwapColumns(slot)
	assert(cols2[#cols2].kind == "skipped" and cols2[#cols2].items[1].id == alt, "skipped: its own column")
	S.pins[slot.slot.key] = alt
	BP.ClearCache()
	local pp = ENV.drive(BP)
	local got
	for _, e in ipairs(pp.slots) do if e.slot.key == slot.slot.key then got = e end end
	assert(got.pick and got.pick.id == alt, "pinned beats skipped")
	S.pins[slot.slot.key], S.skips[alt] = nil, nil
	BP.ClearCache(); ENV.drive(BP)
	-- The right-click menu's Better options: measured against what the row
	-- shows (the item you keep), best gain first, the plan's own pick among
	-- them when it beats it (your other trinket moved over).
	local fake = { slot = slot.slot, ref = 30, keep = 18469, have = true, moreBase = 22,
		pick = { id = 272439, score = 22.89 }, more = { { id = 249473, score = 30, src = { seconds = 600 } }, { id = 272439, score = 22.89, src = { seconds = 300 } } } }
	local lines, inBetter = {}, false
	for _, it in ipairs(BP.RowMenuItems(fake)) do
		if it.header then inBetter = it.text == "Better options"
		elseif inBetter then lines[#lines + 1] = it.text end
	end
	assert(#lines == 2 and lines[1]:find("+36%", 1, true) and lines[2]:find("+4%", 1, true), "gains over the kept item: " .. table.concat(lines, " | "))
	print("swap list ok")
end

-- The journey: slots done (worn picks count at once), a cheer when one
-- gets done (not when Optimize changes the count), a Tier 0.5 step's cheer,
-- and the session's recap.
do
	local Jn = BP.Journey
	local printed = {}
	local oldPrint, oldEquipped, oldPlan, oldChain = BP.Print, IsEquippedItem, BP.LastPlan, BP.Sets.Chain
	BP.Print = function(m) printed[#printed + 1] = m end
	local wearing = {}
	IsEquippedItem = function(id) return wearing[id] or false end
	local plan = { target = 60, spec = "holy", slots = {
		{ slot = { key = "head" }, pick = { id = 5001 } },
		{ slot = { key = "neck" }, pick = { id = 5002 }, have = true },
		{ slot = { key = "back" }, keep = 5003 },
		{ slot = { key = "feet" } } } }
	BP.LastPlan = plan
	local d, t = Jn.PathDone(plan)
	assert(d == 2 and t == 3, "have and keep are done; a slot with no pick isn't counted")
	BiSPathChar.journey = nil
	BP.Fire("PLAN")
	Jn.Session(true)
	Jn.CheckPath()
	assert(#printed == 0, "nothing new: no cheer")
	wearing[5001] = true
	Jn.CheckPath()
	assert(printed[#printed] and printed[#printed]:find("Path complete", 1, true), "the last slot: the whole path")
	-- Optimize changing the count: no cheer, a new baseline.
	wearing[5001] = nil
	plan.slots[2].have = nil
	BP.Fire("PLAN")
	local n = #printed
	Jn.CheckPath()
	assert(#printed == n, "a new plan's count is no cheer")
	wearing[5002] = true
	Jn.CheckPath()
	assert(printed[#printed]:find("2 of 3 slots done", 1, true), "one more slot")
	-- A Tier 0.5 step.
	local cd = 4
	BP.Sets.Chain = function() return { total = 10, done = cd, started = true, nextAt = cd + 1, steps = { [5] = { title = "A" }, [6] = { title = "Bodley's Unfortunate Fate" } } } end
	BiSPathChar.journey.chainDone = 4
	cd = 5
	Jn.CheckChain()
	assert(printed[#printed]:find("step 5 of 10 done", 1, true) and printed[#printed]:find("Bodley", 1, true), "the step, and what's next")
	-- The recap.
	BiSPathChar.journey.session.chain, BiSPathChar.journey.session.done = 4, 1
	Jn.NoteGot()
	local lines = Jn.Recap()
	local all = table.concat(lines, "|")
	assert(all:find("1 more slot done", 1, true) and all:find("1 Tier 0.5 step", 1, true) and all:find("1 pick got", 1, true), "recap: " .. all)
	Jn.PrintRecap()
	assert(printed[#printed]:find("This session", 1, true), "/bpath recap")
	-- The header's meter.
	BP.Toggle("plan")
	assert(pcall(BP.RefreshHeader))
	BP.Print, IsEquippedItem, BP.LastPlan, BP.Sets.Chain = oldPrint, oldEquipped, oldPlan, oldChain
	BiSPathChar.journey = nil
end
print("journey ok")
-- The add-on's art is its own: every texture it asked for under BiS Path's
-- media exists, and none comes from Polestar (whose look changes with it).
do
	local missing, borrowed = {}, {}
	for path in pairs(TEXTURES_SEEN) do
		local low = path:lower()
		if low:find("addons\\polestar", 1, true) then borrowed[#borrowed + 1] = path end
		local rel = low:match("^interface\\addons\\bispath\\(.+)$")
		if rel then
			local file = rel:gsub("\\", "/")
			local f = io.open(file, "rb") or io.open(file .. ".tga", "rb") or io.open(file .. ".blp", "rb")
			if f then f:close() else missing[#missing + 1] = path end
		end
	end
	table.sort(missing); table.sort(borrowed)
	assert(#borrowed == 0, "Polestar's art used: " .. table.concat(borrowed, ", "))
	assert(#missing == 0, "art missing: " .. table.concat(missing, ", "))
end
print("own art ok")
print("harness ok")
