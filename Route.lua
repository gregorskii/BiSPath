-- The route: Polestar's own Lookup builds the guide to each picked item from
-- the very source the plan chose (Lookup.BuildGuide("item", id, row)), and
-- the steps go into one guide, registered through Polestar's public API
-- (Lookup.RegisterPlanner, RegisterGuide, Engine.SetGuide). Nothing about
-- getting an item is worked out here: quest chains, prerequisites, drops,
-- crafts and the arrow are Polestar's.

local _, ns = ...
local BP = ns.BP

-- Safety net: a route step in the other faction's capital.
function BP.EnemyCapital(steps)
	local bad = BP.EnemyCapitals()
	for _, st in ipairs(steps) do
		if st.map and bad[st.map] then return bad[st.map] end
		for _, g in ipairs(st.goals or {}) do
			local m = g.map or (g.spots and g.spots[1] and g.spots[1].map)
			if m and bad[m] then return bad[m] end
		end
	end
end

local KIND_ORDER = { quests = 1, vendors = 2, crafting = 3, farming = 4, dungeons = 5, raids = 6, pvp = 7 }

local current -- { title, steps }

-- A source row's identity, to find it again after a /reload.
local function rowKey(row)
	local src = row and row.src or {}
	return (row and row.type or "?") .. ":" .. tostring(src.quest or src.npc or src.object or src.spell or src.skillLine or "")
end

-- Goals that mean the same thing twice in a merged route: a quest taken,
-- finished or handed in for one pick is not done again for the next, nor a
-- profession trained or a recipe learned.
local function goalKey(g)
	local t = g.t
	if (t == "accept" or t == "turnin" or t == "complete") and g.quest then return t .. ":" .. g.quest end
	if t == "train" then return "train:" .. tostring(g.skillLine or g.skill) .. ":" .. tostring(g.rank) end
	if t == "learn" and g.spell then return "learn:" .. g.spell end
	if t == "skill" then return "skill:" .. tostring(g.skillLine or g.skill) .. ":" .. tostring(g.level) end
	if (t == "kill" or t == "collect" or t == "interact" or t == "use") and g.quest and g.oi then
		return t .. ":" .. g.quest .. "." .. g.oi
	end
	return nil
end

local function placeKey(st)
	-- A step of only travel (goto) to the same place as the step before it.
	local only = st.goals and st.goals[1] and #st.goals == 1 and st.goals[1].t == "goto" and st.goals[1]
	if only and only.x and only.y then return string.format("%s:%.0f:%.0f", tostring(only.map), only.x, only.y) end
end

local function dedupe(steps)
	local seen, out, lastPlace = {}, {}, nil
	local dropped = 0
	for _, st in ipairs(steps) do
		local keep = {}
		for _, g in ipairs(st.goals or {}) do
			local k = goalKey(g)
			if k and seen[k] then dropped = dropped + 1 else
				if k then seen[k] = true end
				keep[#keep + 1] = g
			end
		end
		local place = placeKey(st)
		if #keep > 0 and not (place and place == lastPlace) then
			st.goals = keep
			out[#out + 1] = st
			lastPlace = place
		else
			dropped = dropped + 1
		end
	end
	return out, dropped
end
BP.DedupeSteps = dedupe

local function buildSteps(list)
	local PS = Polestar
	local steps, failed = {}, {}
	for _, p in ipairs(list) do
		local row = p.row
		if not row then
			for _, r in ipairs(PS.Lookup.Sources("item", p.id, true) or {}) do
				if rowKey(r) == p.key then row = r break end
			end
		end
		local def, why
		if row then def, why = BP.GuideDef(p.id, row) else why = "source gone" end
		local enemy = def and def.steps and BP.EnemyCapital(def.steps)
		if enemy then
			def, why = nil, "it leads to " .. enemy
		end
		if def and def.steps and #def.steps > 0 then
			-- Copies: the merge drops repeated goals, and the cached def is shared
			-- (the Checklist, a later build in another order).
			for _, st in ipairs(def.steps) do
				local c = {}
				for k, v in pairs(st) do c[k] = v end
				c.goals = {}
				for i, g in ipairs(st.goals or {}) do c.goals[i] = g end
				steps[#steps + 1] = c
			end
		else
			local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
			failed[#failed + 1] = (name or "?") .. " (" .. tostring(why) .. ")"
		end
	end
	local deduped, dropped = dedupe(steps)
	if dropped > 0 and BP.LastLog then BP.LastLog.routeDropped = dropped end
	return deduped, failed
end

-- The route's guide: this session's steps, else the steps saved with the
-- route (a copy each time: Polestar keeps and escapes what it registers).
local function planner()
	if not current then
		local saved = BP.Settings().route
		if saved and type(saved.steps) == "table" and #saved.steps > 0 then
			current = { title = saved.title, steps = saved.steps }
		elseif saved and saved.picks and #saved.picks > 0 then
			local steps = buildSteps(saved.picks) -- routes saved before steps were kept
			if #steps == 0 then return nil, "noguide" end
			current = { title = saved.title, steps = steps }
		else
			return nil, "noguide"
		end
	end
	return { title = current.title, steps = BP.DataCopy(current.steps), category = "Lookup" }
end

local registered = false
local function ensurePlanner()
	if registered then return true end
	local L = Polestar and Polestar.Lookup
	if not (L and L.RegisterPlanner) then return false end
	L.RegisterPlanner("bispath", planner)
	registered = true
	return true
end
BP.On("LOGIN", function() if Polestar and Polestar.Lookup then ensurePlanner() end end)

-- plan: BP.Optimize's. Returns guideId or nil, message.
function BP.BuildRoute(plan)
	local PS = Polestar
	if not (PS and PS.Lookup and PS.RegisterGuide and PS.Engine and PS.Engine.SetGuide) then
		return nil, "Polestar's guide API is not there."
	end
	if not ensurePlanner() then return nil, "Polestar's Lookup is not there." end
	if not plan then return nil, "Press Optimize first." end
	if InCombatLockdown and InCombatLockdown() then return nil, "Not in combat: build the route once you are out of it." end

	-- The picks in value order (most gain per hour first, bundled runs
	-- counted once); with a session budget, only what fits it.
	local picks = {}
	for _, e in ipairs(plan.slots) do
		if e.pick and e.src and not e.skipRoute and not e.have and (not plan.limited or e.inSession) then
			picks[#picks + 1] = e
		end
	end
	table.sort(picks, function(a, b)
		if a.order and b.order and a.order ~= b.order then return a.order < b.order end
		local ka, kb = KIND_ORDER[a.src.kind] or 9, KIND_ORDER[b.src.kind] or 9
		if ka ~= kb then return ka < kb end
		return (a.pick.req or 0) < (b.pick.req or 0)
	end)

	local list, saved = {}, {}
	for _, e in ipairs(picks) do
		list[#list + 1] = { id = e.pick.id, row = e.src.row }
		saved[#saved + 1] = { id = e.pick.id, key = rowKey(e.src.row) }
	end
	local steps, failed = buildSteps(list)
	if #steps == 0 then return nil, "Polestar could not build a guide for any pick." end

	local title = string.format("BiS Path · level %d · %s effort", plan.target, BP.EFFORT_LABEL[plan.effort] or plan.effort)
	if plan.session then title = title .. string.format(" · %d h session", plan.session) end
	current = { title = title, steps = BP.DataCopy(steps) }
	-- Saved whole: after a /reload the guide comes back from these steps,
	-- exactly as built, without asking Polestar again.
	BP.Settings().route = { title = title, picks = saved, steps = BP.DataCopy(steps), at = time and time() or nil }
	-- Open it in a tab of its own, as Polestar opens its item guides
	-- (Lookup.Guide: register, then a new tab; a BiS Path tab already open is
	-- rebuilt in place). Never Engine.SetGuide: that replaces the active tab,
	-- the leveling route.
	local gid, why
	if PS.Lookup.Guide then
		gid, why = PS.Lookup.Guide("bispath", 1)
	else
		local guide
		guide, why = PS.Lookup.BuildGuide("bispath", 1)
		if guide and PS.RegisterGuide(guide) and PS.Engine.OpenTab then
			gid = PS.Engine.OpenTab(guide.id, true) and guide.id or nil
			if not gid then why = "tabs" end
		end
	end
	if not gid then
		if why == "tabs" then return nil, "Polestar's guide window has no free tab: close one and press Build again." end
		return nil, "Polestar refused the route: " .. tostring(why)
	end
	local guide = { id = gid }
	if #failed > 0 then
		BP.Print("Polestar has no guide for: " .. table.concat(failed, ", ") .. ". They stay in your plan.")
	end
	return guide.id, #picks - #failed
end

-- Polestar rebuilds generated tabs while it loads, before BiS Path's files
-- run, so it cannot rebuild this one. Register the saved route as soon as the
-- saved variables are in (before PLAYER_LOGIN, when Polestar reopens the
-- tabs): the tab finds its guide and stays.
ensurePlanner()
BP.On("LOADED", function()
	local saved = BP.Settings().route
	if not (saved and ((saved.steps and #saved.steps > 0) or (saved.picks and #saved.picks > 0))) then return end
	local L = Polestar and Polestar.Lookup
	if not (L and L.BuildGuide and Polestar.RegisterGuide) then return end
	local ok, guide = pcall(L.BuildGuide, "bispath", 1)
	if ok and guide then pcall(Polestar.RegisterGuide, guide) end
end)
