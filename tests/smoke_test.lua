-- End-to-end smoke test: optimize, route, checklist, details, with each bug
-- we fixed held as an assertion. Run: luajit tests/smoke_test.lua
local here = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."
local ENV = dofile(here .. "/tests/env.lua")
local BP, frames = ENV.load()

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
	assert(not (e.pick and e.pick.id == 1013 and e.pick.src), "a Darkmoon Faire vendor's item was planned")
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
print("pvp: shoulder 1012 offered,", BP.EffortText(got[1012].src.seconds), "rank", got[1012].src.rank, BP.PvPPace(got[1012].src.seconds))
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
print("harness ok")
