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

-- Polestar's reputation guide for a faction: a guide of its Reputation
-- category whose title or keywords name it ("Gelkis and Magram Centaur
-- Reputation" for the Magram). -> guideId, title | nil
local repGuides = {}
function BP.RepGuide(faction, name)
	local key = tostring(faction or name)
	local hit = repGuides[key]
	if hit == false then return nil end
	if hit then return hit.id, hit.title end
	local G = Polestar and Polestar.Guides
	local found = false
	if G and G.List and G.Get and name then
		local want = name:lower():gsub(" clan centaur$", ""):gsub("^the ", "")
		for _, h in ipairs(G.List() or {}) do
			local def = G.Get(h.id)
			if def and (def.category == "Reputation" or def.kind == "reputation") then
				local kw = type(def.keywords) == "table" and table.concat(def.keywords, ", ") or tostring(def.keywords or "")
				local text = ((def.title or "") .. " " .. kw):lower()
				if text:find(want, 1, true) then found = { id = h.id, title = def.title or h.id }; break end
			end
		end
	end
	repGuides[key] = found
	if found then return found.id, found.title end
end

-- Opens one of Polestar's guides in a tab of its own (the levelling guide stays).
function BP.OpenPolestarGuide(guideId)
	local E = Polestar and Polestar.Engine
	if E and E.OpenTab then
		local ok, res = pcall(E.OpenTab, guideId, true)
		if ok and res then return true end
	end
	BP.Print("Open it from Polestar's guide menu.")
	return false
end

-- Polestar's hand-written guide for an item, when it has one (a class quest
-- guide such as Blood of Morphaz): its steps carry the tips, warnings and the
-- best way in. Whole reputation guides are left to their own tab.
local function curatedSteps(id, row)
	local L, G = Polestar and Polestar.Lookup, Polestar and Polestar.Guides
	if not (L and L.CuratedGuide and G and G.Get and G.ReadSteps) then return nil end
	local ok, gid = pcall(L.CuratedGuide, "item", id)
	if not (ok and gid) and row and row.type == "quest" and row.src and row.src.quest then
		ok, gid = pcall(L.CuratedGuide, "quest", row.src.quest)
	end
	if not (ok and gid) then return nil end
	local def = G.Get(gid)
	if not def or def.category == "Reputation" or def.kind == "reputation" then return nil end
	local okS, steps = pcall(G.ReadSteps, def)
	if okS and type(steps) == "table" and #steps > 0 and #steps <= 40 then return BP.DataCopy(steps), def.title end
end

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
BP.STANDING = STANDING

-- A step that asks for the standing a chain's stage wants, before that stage.
local function repStep(need)
	local _, title = BP.RepGuide(need.faction, need.name)
	local want = STANDING[need.standing] or tostring(need.standing)
	local note = string.format("%s wants %s with %s first (you are %s).", need.questTitle or "The next quest", want, need.name, STANDING[need.have] or "?")
	if title then note = note .. " Polestar's guide \"" .. title .. "\" shows how: BiS Path's details panel opens it." end
	return { title = need.name, note = note,
		goals = { { t = "rep", faction = need.faction, factionName = need.name, standing = need.standing } } }
end

-- Polestar's reputation guide for a standing a stage wants, embedded as it is:
-- its own branches (the Desolace guide picks Gelkis or Magram from what you
-- carry) and checks. Each step gets Polestar's own condition "while below that
-- standing" (`when !rep`), so the moment you reach it Polestar passes the rest
-- by itself. Kept together (its jumps between its own steps must not skip
-- another pick's), and closed by the reputation step. nil without a guide.
local function repGuideSteps(need)
	local gid = BP.RepGuide(need.faction, need.name)
	local G = Polestar and Polestar.Guides
	local def = gid and G and G.Get and G.Get(gid)
	if not (def and G.ReadSteps) then return nil end
	local ok, steps = pcall(G.ReadSteps, def)
	if not (ok and type(steps) == "table" and #steps > 0) then return nil end
	local out = BP.DataCopy(steps)
	for _, st in ipairs(out) do
		local when = {}
		for i, w in ipairs(st.when or {}) do when[i] = w end
		when[#when + 1] = { k = "rep", faction = need.faction, standing = need.standing, neg = true }
		st.when = when
	end
	return out, def.title
end
BP.RepGuideSteps = repGuideSteps

local function located(g)
	if g.map and g.x and g.y then return { map = g.map, x = g.x, y = g.y } end
	local sp = type(g.spots) == "table" and g.spots[1]
	if type(sp) == "table" and sp.map and sp.x and sp.y then return { map = sp.map, x = sp.x, y = sp.y } end
end
local function stepStart(st)
	for _, g in ipairs(st.goals or {}) do local p = located(g); if p then return p end end
end
local function stepEnd(st)
	local goals = st.goals or {}
	for i = #goals, 1, -1 do local p = located(goals[i]); if p then return p end end
end

-- Travel time between two places: Polestar's documented estimate, else a
-- rough one (same map: the distance; another map: a flight's worth).
local function travel(from, to)
	if not (from and to) then return 0 end
	local Nav = Polestar and Polestar.Nav and Polestar.Nav.API
	if Nav and Nav.Estimate then
		local ok, secs = pcall(Nav.Estimate, from.map, from.x, from.y, to.map, to.x, to.y)
		if ok and type(secs) == "number" then return secs end
	end
	if from.map == to.map then
		local dx, dy = (from.x or 0) - (to.x or 0), (from.y or 0) - (to.y or 0)
		return math.sqrt(dx * dx + dy * dy) * 6
	end
	return 900
end

-- The picks' stages in one line: each pick's own steps stay in order, and the
-- next step is always the quickest to reach of the picks' next ones, from
-- where the last one ended (ties: the pick worth more first).
local function unitSteps(u) return u.block or { u } end

local function interleave(segments)
	local out = {}
	local pos
	if Polestar and Polestar.PlayerPoint then
		local ok, p = pcall(Polestar.PlayerPoint)
		if ok and type(p) == "table" and p.map then pos = p end
	end
	local at = {}
	for i = 1, #segments do at[i] = 1 end
	while true do
		local best, bestCost
		for i, seg in ipairs(segments) do
			local unit = seg[at[i]]
			if unit then
				local place = stepStart(unitSteps(unit)[1])
				-- A step with no place (a quest whose giver Polestar can't locate) has no
				-- arrow: it goes after every step Polestar can place, not first.
				local cost = place and travel(pos, place) or 1e9
				if not bestCost or cost < bestCost then best, bestCost = i, cost end
			end
		end
		if not best then break end
		local unit = segments[best][at[best]]
		at[best] = at[best] + 1
		local list = unitSteps(unit)
		for _, st in ipairs(list) do out[#out + 1] = st end
		for k = #list, 1, -1 do
			local e = stepEnd(list[k])
			if e then pos = e break end
		end
	end
	return out
end
BP.Interleave = interleave
BP.Travel = travel

-- Basic steps for a quest pick Polestar cannot build a guide for: each open
-- stage of its chain, picked up and handed in at its givers (placed where
-- Polestar knows them), its objectives in Polestar's quest window.
local function basicQuestSteps(questId)
	local C, L = Polestar and Polestar.Codex, Polestar and Polestar.Lookup
	if not (C and L) then return nil end
	local okP, p = pcall(L.PlayerInfo)
	local ok, chain = pcall(L.QuestChain, questId, okP and p or nil)
	if not (ok and type(chain) == "table" and #chain > 0) then
		local q = C.Quest(questId)
		chain = q and { q } or {}
	end
	local from
	if Polestar.PlayerPoint then
		local okF, f = pcall(Polestar.PlayerPoint)
		if okF then from = f end
	end
	local steps = {}
	for _, q in ipairs(chain) do
		if type(q) == "number" then q = C.Quest(q) end
		if type(q) == "table" and q.id then
			local function at(ends)
				if not (ends and L.QuestEnd) then return nil end
				local okE, e = pcall(L.QuestEnd, ends, from, nil, true)
				return okE and e or nil
			end
			local giver, finish = at(q.start), at(q["end"])
			local accept = { t = "accept", quest = q.id, title = q.title, npc = giver and giver.npc, npcName = giver and giver.name }
			if giver and giver.spawn then accept.map, accept.x, accept.y = giver.spawn.map, giver.spawn.x, giver.spawn.y end
			local turnin = { t = "turnin", quest = q.id, title = q.title, npc = finish and finish.npc, npcName = finish and finish.name }
			if finish and finish.spawn then turnin.map, turnin.x, turnin.y = finish.spawn.map, finish.spawn.x, finish.spawn.y end
			steps[#steps + 1] = { title = q.title or "Quest", bpFallback = true,
				goals = { accept, { t = "complete", quest = q.id, title = q.title }, turnin } }
		end
	end
	return #steps > 0 and steps or nil
end
BP.BasicQuestSteps = basicQuestSteps

-- A quest you could take right now: Polestar sees nothing barring you (side,
-- race, class, profession, level, done), it isn't in your log, and what
-- comes before it is done.
local function canTakeNow(qid)
	local C, L = Polestar and Polestar.Codex, Polestar and Polestar.Lookup
	local K = Polestar and Polestar.Compat
	local q = qid and C and C.Quest(qid)
	if not (q and L and L.QuestBlock and K) then return false end
	local okP, p = pcall(L.PlayerInfo)
	if not okP then return false end
	local okB, why = pcall(L.QuestBlock, q, p)
	if not okB or why then return false end
	if K.IsOnQuest and K.IsOnQuest(qid) then return false end
	for _, pid in ipairs(q.pre or {}) do
		if not K.IsQuestCompleted(pid) then return false end
	end
	if q.preAny and #q.preAny > 0 then
		local any = false
		for _, pid in ipairs(q.preAny) do if K.IsQuestCompleted(pid) then any = true; break end end
		if not any then return false end
	end
	return true
end
BP.CanTakeQuestNow = canTakeNow

-- Every quest you can take now first, nearest next, then the rest as built:
-- you pick the whole lot up before the runs, not one at a time between them.
-- (A step that only takes quests; a later stage of a chain waits its turn.)
local function pickupsFirst(steps)
	local first, rest = {}, {}
	for _, st in ipairs(steps) do
		local goals = st.goals or {}
		local onlyTakes = #goals > 0
		for _, g in ipairs(goals) do
			if not (g.t == "accept" and g.quest and canTakeNow(g.quest)) then onlyTakes = false; break end
		end
		if onlyTakes then first[#first + 1] = st else rest[#rest + 1] = st end
	end
	if #first < 2 then return steps end
	-- Nearest next from where you are (as the picks are interleaved).
	local segs = {}
	for i, st in ipairs(first) do segs[i] = { st } end
	local out = interleave(segs)
	for _, st in ipairs(rest) do out[#out + 1] = st end
	return out
end
BP.PickupsFirst = pickupsFirst

local function buildSteps(list)
	local PS = Polestar
	local segments, failed = {}, {}
	for _, p in ipairs(list) do
		local row = p.row
		if not row then
			for _, r in ipairs(BP.ItemSources(p.id, true)) do
				if rowKey(r) == p.key then row = r break end
			end
		end
		local seg = {}
		local curated, title = curatedSteps(p.id, row)
		local def, why
		if curated then
			for _, st in ipairs(curated) do seg[#seg + 1] = st end
			p.curated = title
		elseif row and row.type == "auction" then
			-- A buy: one step, to the auctioneer.
			local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(p.id))
				or (PS.Codex and PS.Codex.Name and PS.Codex.Name("item", p.id)) or ("item " .. p.id)
			def = { steps = { { title = "Buy " .. name .. " at the Auction House", bpFallback = true,
				goals = { { t = "buy", item = p.id, itemName = name, count = 1 } } } } }
		elseif row then
			def, why = BP.GuideDef(p.id, row)
			if not (def and def.steps and #def.steps > 0) and row.type == "quest" and row.src and row.src.quest then
				local basic = basicQuestSteps(row.src.quest)
				if basic then def, p.basic = { steps = basic }, true end
			end
		else
			why = "source gone"
		end
		if not curated and def and def.steps and #def.steps > 0 then
			-- Copies: the merge drops repeated goals, and the cached def is shared
			-- (the Checklist, a later build in another order).
			for _, st in ipairs(def.steps) do
				local c = {}
				for k, v in pairs(st) do c[k] = v end
				c.goals = {}
				for i, g in ipairs(st.goals or {}) do c.goals[i] = g end
				seg[#seg + 1] = c
			end
		end
		if #seg > 0 then
			-- Every step says which pick it is for (Polestar shows a step's note).
			local itemName = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(p.id))
				or (PS.Codex and PS.Codex.Name and PS.Codex.Name("item", p.id)) or ("item " .. p.id)
			local forText = "For: " .. itemName .. (p.slot and (" (" .. p.slot .. ")") or "")
			for _, st in ipairs(seg) do
				st.note = st.note and (st.note .. "  " .. forText) or forText
				st.bpFor = st.bpFor or p.id -- the tracker follows Polestar's step by this
			end
			-- A standing a stage wants: Polestar's reputation guide, live, then the
			-- reputation step, as one block just before that stage.
			for _, need in ipairs(p.repNeeds or {}) do
				local at = 1
				for i, st in ipairs(seg) do
					for _, g in ipairs(st.goals or {}) do
						if g.t == "accept" and g.quest == need.quest then at = i break end
					end
					if at ~= 1 then break end
				end
				local block = repGuideSteps(need) or {}
				local rs = repStep(need)
				block[#block + 1] = rs
				for _, st in ipairs(block) do
					st.note = st.note and (st.note .. "  " .. forText) or forText
					st.bpFor = st.bpFor or p.id
				end
				table.insert(seg, at, { block = block })
			end
			segments[#segments + 1] = seg
		else
			local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(p.id) or ("item " .. p.id)
			failed[#failed + 1] = (name or "?") .. " (" .. BP.GuideWhy(why) .. ")"
		end
	end
	local steps = pickupsFirst(interleave(segments))
	local deduped, dropped = dedupe(steps)
	if dropped > 0 and BP.LastLog then BP.LastLog.routeDropped = dropped end
	return deduped, failed
end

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
		if e.pick and e.src and not e.skipRoute and not e.have and not e.small and (not plan.limited or e.inSession) then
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
		list[#list + 1] = { id = e.pick.id, row = e.src.row, repNeeds = e.src.repNeeds, slot = e.slot.label }
		saved[#saved + 1] = { id = e.pick.id, key = rowKey(e.src.row), repNeeds = BP.DataCopy(e.src.repNeeds) }
	end
	local steps, failed = buildSteps(list)
	if #steps == 0 then return nil, "Polestar could not build a guide for any pick." end

	local title = string.format("BiS Path · level %d · %s", plan.target, BP.PlanEffortText(plan))
	if plan.session then title = title .. string.format(" · %d h session", plan.session) end
	local prevCurrent, prevSaved = current, BP.Settings().route
	current = { title = title, steps = BP.DataCopy(steps) }
	-- Saved whole: after a /reload the guide comes back from these steps,
	-- exactly as built, without asking Polestar again.
	BP.Settings().route = { title = title, picks = saved, steps = BP.DataCopy(steps), at = time and time() or nil }
	-- Open it in a tab of its own, as Polestar opens its item guides
	-- (Lookup.Guide: register, then a new tab; a BiS Path tab already open is
	-- rebuilt in place). Never Engine.SetGuide: that replaces the active tab,
	-- the leveling route.
	local gid, why
	local function open()
		if PS.Lookup.Guide then return PS.Lookup.Guide("bispath", 1) end
	end
	if PS.Lookup.Guide then
		gid, why = open()
		-- Polestar refuses a whole guide for one step it won't take: try again
		-- without the basic steps, and say which picks they were for.
		if not gid and why ~= "tabs" then
			local kept, droppedFor = {}, {}
			for _, st in ipairs(current.steps) do
				if st.bpFallback then droppedFor[st.note or "?"] = true else kept[#kept + 1] = st end
			end
			if #kept < #current.steps and #kept > 0 then
				current.steps = kept
				BP.Settings().route.steps = BP.DataCopy(kept)
				gid, why = open()
				if gid then
					local names = {}
					for note in pairs(droppedFor) do names[#names + 1] = (note:match("For: ([^%(]+)") or note):gsub("%s+$", "") end
					BP.Print("Polestar would not take the basic steps for: " .. table.concat(names, ", ") .. ". Use their Details instead.")
				end
			end
		end
	else
		local guide
		guide, why = PS.Lookup.BuildGuide("bispath", 1)
		if guide and PS.RegisterGuide(guide) and PS.Engine.OpenTab then
			gid = PS.Engine.OpenTab(guide.id, true) and guide.id or nil
			if not gid then why = "tabs" end
		end
	end
	if not gid then
		-- Refused: the route you had stays.
		current, BP.Settings().route = prevCurrent, prevSaved
		if why == "tabs" then return nil, "Polestar's guide window has no free tab: close one and press Build again." end
		return nil, "Polestar refused the route: " .. tostring(why)
	end
	local guide = { id = gid }
	if #failed > 0 then
		BP.Print("Polestar has no guide for: " .. table.concat(failed, ", ") .. ". They stay in your plan.")
	end
	return guide.id, #picks - #failed
end

-- Forget the route: this session's steps, the saved ones, and its Polestar tab.
function BP.ClearRoute()
	current = nil
	BP.Settings().route = nil
	local E = Polestar and Polestar.Engine
	if E and E.GetTabs and E.CloseTab then
		local ok, tabs = pcall(E.GetTabs)
		for i, t in ipairs(ok and type(tabs) == "table" and tabs or {}) do
			if t.guideId == "lookup/bispath/1" then pcall(E.CloseTab, i, true) break end
		end
	end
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
