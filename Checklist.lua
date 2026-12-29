-- The Checklist: what the current plan takes, worked out from the steps
-- Polestar itself builds for each pick (Lookup.BuildGuide("item", id, row)):
-- money, materials (with what you already have), reputations, professions,
-- dungeons and group content, and a line per item. Prices come from
-- Polestar's Materials (your own Auction House searches, or Auctionator) and
-- the Codex's vendor prices. Nothing is curated by hand: it follows the plan.
--
-- BP.Checklist(plan) -> data (cached per plan)
-- BP.GuideDef(id, row) -> Polestar's guide def for one pick (shared with Route.lua)

local _, ns = ...
local BP = ns.BP

local function codex() return Polestar and Polestar.Codex end

---------------------------------------------------------------------------
-- Polestar's item guides, shared with the route
---------------------------------------------------------------------------

local defs = {}
function BP.GuideDef(id, row)
	local key = id .. ":" .. tostring(row and row.type) .. ":" .. tostring(row and row.src and (row.src.quest or row.src.npc or row.src.spell or row.src.object))
	if defs[key] == nil then
		local L = Polestar and Polestar.Lookup
		local ok, def, why = pcall(L.BuildGuide, "item", id, row)
		if ok and def then defs[key] = def else defs[key] = { failed = ok and why or "error" } end
	end
	local d = defs[key]
	if d.failed then return nil, d.failed end
	return d
end
function BP.ClearGuideDefs() defs = {} end

-- Why Polestar couldn't build a pick's guide, in words (its codes: "noguide"...).
local GUIDE_WHY = { noguide = "it has no steps for this one", error = "building its steps failed", ["source gone"] = "its source isn't in Forever" }
function BP.GuideWhy(code)
	return GUIDE_WHY[tostring(code)] or "it can't build steps for this one"
end

---------------------------------------------------------------------------
-- Reagents, from Polestar's profession guides (their craft goals)
---------------------------------------------------------------------------

local reagentIndex
local function reagentsFor(item, spell)
	if not reagentIndex then
		reagentIndex = { byItem = {}, bySpell = {} }
		local G = Polestar and Polestar.Guides
		if G and G.List and G.ReadSteps then
			for _, h in ipairs(G.List() or {}) do
				local def = G.Get(h.id)
				if def and (def.kind == "profession" or def.category == "Professions") then
					local ok, steps = pcall(G.ReadSteps, def)
					for _, st in ipairs(ok and type(steps) == "table" and steps or {}) do
						for _, g in ipairs(st.goals or {}) do
							if g.t == "craft" and type(g.reagents) == "table" and g.reagents[1] then
								local copy = {}
								for _, r in ipairs(g.reagents) do copy[#copy + 1] = { item = r.item, count = r.count or 1, name = r.itemName } end
								if g.item then reagentIndex.byItem[g.item] = copy end
								if g.spell then reagentIndex.bySpell[g.spell] = copy end
							end
						end
					end
				end
			end
		end
	end
	return (spell and reagentIndex.bySpell[spell]) or reagentIndex.byItem[item]
end

-- Forever's crafted Tier 1 isn't in Polestar's guides: its pattern's reagents (Tier1.lua).
local function tier1(item)
	local list = BP.Tier1 and BP.Tier1.Reagents and BP.Forever and BP.Forever.RAID_ITEMS[item] and BP.Tier1.Reagents(item)
	if not list then return nil end
	local out = {}
	for _, r in ipairs(list) do out[#out + 1] = { item = r.id, count = r.count, name = r.name } end
	return out
end
BP.Reagents = function(item, spell) return reagentsFor(item, spell) or tier1(item) end

---------------------------------------------------------------------------
-- Prices and counts
---------------------------------------------------------------------------

-- A vendor's price for the item (Codex vendor sources' cost), in copper.
local function vendorPrice(item)
	local C = codex()
	local rec = C and C.Item(item)
	local best
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "vendor" and s.cost and (not best or s.cost < best) then best = s.cost end
	end
	return best
end

-- How an item is had: "loot" (drops or objects), "vendor", "quest" (only
-- quests give it: Cenarion Hold's badges), or "ah" (nothing drops, sells or
-- gives it: the Auction House, or fishing and crafting).
local function wayOf(item)
	local C = codex()
	local rec = C and C.Item(item)
	local loot, vendor, quest = false, false, false
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "drop" or s.type == "object" or s.type == "container" then loot = true
		elseif s.type == "vendor" then vendor = true
		elseif s.type == "quest" then quest = true end
	end
	if vendor then return "vendor" end
	if loot then return "loot" end
	if quest then return "quest" end
	return "ah"
end
BP._wayOf = wayOf

local function ahPrice(item, count)
	local M = Polestar and Polestar.Materials
	if not (M and M.Price) then return nil end
	local ok, copper = pcall(M.Price, item, count)
	return ok and copper or nil
end

local function have(item)
	local M = Polestar and Polestar.Materials
	if M and M.Have then
		local ok, n = pcall(M.Have, item)
		if ok and n then return n end
	end
	return (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(item, true)) or (GetItemCount and GetItemCount(item, true)) or 0
end

---------------------------------------------------------------------------
-- The checklist
---------------------------------------------------------------------------

local cached, cachedFor
function BP.Checklist(plan)
	if not plan then return nil end
	if cachedFor == plan and cached then return cached end
	local C = codex()
	local data = {
		items = {}, materials = {}, reps = {}, profs = {}, groups = {}, elites = {},
		money = { vendor = 0, ah = 0, unpriced = 0 }, seconds = 0,
		currencies = {}, curIndex = {},
	}
	local matIndex, seenObjective = {}, {}
	-- Buys: picks that share a chain (the Virtuous Crown and Robe, both through
	-- Three Kings of Flame) each list its Hallowed Brazier. Within one pick's
	-- steps they add up; across picks, the most any one pick needs.
	local buyCounted = {} -- item -> already on the list from earlier picks
	local function material(item, name, count, why)
		if not item then return end
		local m = matIndex[item]
		if not m then
			m = { item = item, name = name, count = 0, why = {}, way = wayOf(item) }
			matIndex[item] = m
			data.materials[#data.materials + 1] = m
		end
		m.count = m.count + (count or 1)
		m.why[why] = true
	end

	for _, e in ipairs(plan.slots) do
		if e.pick and e.src and not e.have and not e.small and (not plan.limited or e.inSession) then
			local id, row = e.pick.id, e.src.row
			local entry = { id = id, slot = e.slot.label, kind = e.src.kind, seconds = e.src.seconds, group = e.src.group, quests = 0, steps = 0 }
			data.items[#data.items + 1] = entry
			data.seconds = data.seconds + (e.src.seconds or 0)
			local def, why = BP.GuideDef(id, row)
			entry.failed = not def and why or nil
			-- Dungeons and raids to run.
			local inst = row.instance and C and C.Instance(row.instance)
			if not inst and row.src and row.src.npc and C then
				local npc = C.Npc(row.src.npc)
				inst = npc and npc.instance and C.Instance(npc.instance)
			end
			local buys, buyOrder = {}, {} -- item -> { n, name }: this pick's buys, in step order
			for _, st in ipairs(def and def.steps or {}) do
				entry.steps = entry.steps + 1
				for _, g in ipairs(st.goals or {}) do
					if g.t == "accept" then entry.quests = entry.quests + 1 end
					if g.group then
						data.elites[#data.elites + 1] = { id = id, title = g.title or st.title }
						entry.group = true
					end
					local objKey = g.quest and g.oi and (g.quest .. "." .. g.oi)
					-- The same quest objective for another pick of the chain is counted once.
					local repeated = objKey and seenObjective[objKey]
					if repeated then
						entry.repeats = (entry.repeats or 0) + 1
					elseif g.t == "collect" and g.item and g.item ~= id and not g.rewardOf then
						if objKey then seenObjective[objKey] = true end
						material(g.item, g.itemName, g.count, "quest")
					elseif g.t == "buy" and g.item and g.item ~= id then
						local b = buys[g.item]
						if not b then
							b = { n = 0, name = g.itemName, item = g.item }
							buys[g.item] = b
							buyOrder[#buyOrder + 1] = b
						end
						b.n = b.n + (g.count or 1)
					elseif g.t == "buy" and g.item == id then
						entry.price = vendorPrice(id)
					elseif g.t == "rep" then
						data.reps[#data.reps + 1] = { faction = g.faction, name = g.factionName, standing = g.standing, id = id }
					elseif g.t == "train" or g.t == "skill" then
						local p = data.profs[g.skill or "?"] or { name = g.skill, level = 0, train = false }
						data.profs[g.skill or "?"] = p
						if g.t == "skill" and (g.level or 0) > p.level then p.level = g.level end
						if g.t == "train" then p.train = g.rank or true end
					elseif g.t == "learn" then
						entry.learn = g.spellName
					elseif g.t == "craft" then
						entry.craft = true
						for _, r in ipairs(reagentsFor(g.item, g.spell) or {}) do
							material(r.item, r.name, (r.count or 1) * (g.count or 1), "craft")
						end
					end
				end
			end
			for _, b in ipairs(buyOrder) do
				local more = b.n - (buyCounted[b.item] or 0)
				if more > 0 then
					material(b.item, b.name, more, "buy")
					buyCounted[b.item] = b.n
				end
			end
			if inst then
				local key = inst.name or row.instance
				data.groups[key] = data.groups[key] or { name = key, kind = inst.kind, items = {} }
				table.insert(data.groups[key].items, id)
			elseif e.src.kind == "dungeons" or e.src.kind == "raids" then
				local key = (row.label or "Group quest")
				data.groups[key] = data.groups[key] or { name = key, kind = e.src.kind == "raids" and "raid" or "dungeon", quest = true, items = {} }
				table.insert(data.groups[key].items, id)
			end
			if entry.price then data.money.vendor = data.money.vendor + entry.price end
			-- Paid in a currency (Pix Xizzix's Reals): added up a currency.
			local curId, n, guess
			if BP.CurrencyNeed then curId, n, guess = BP.CurrencyNeed(row, id) end
			if curId then
				local cur = data.curIndex[curId]
				if not cur then
					local kind = BP.CURRENCY and BP.CURRENCY[curId] or {}
					cur = { id = curId, name = kind.name or ("item " .. curId), how = kind.how, total = 0, items = {},
						vendor = row.label, npc = row.src and row.src.npc, zone = row.zone, map = row.map, x = row.x, y = row.y }
					data.curIndex[curId] = cur
					data.currencies[#data.currencies + 1] = cur
				end
				cur.total = cur.total + n
				cur.guess = cur.guess or guess
				cur.items[#cur.items + 1] = { id = id, n = n, guess = guess }
			end
			-- Standings a chain's stages want (Polestar's steps ask only the reward quest's).
			for _, need in ipairs(e.src.repNeeds or {}) do
				data.reps[#data.reps + 1] = { faction = need.faction, name = need.name, standing = need.standing, id = id, stage = need.questTitle }
			end
		end
	end

	data.money.items = data.money.vendor -- the picks bought outright
	BP.RefreshMaterials(data)
	cached, cachedFor = data, plan
	return data
end

function BP.ClearChecklist() cached, cachedFor = nil, nil end

-- The shopping list's live part: what you hold now (bags, bank, mail), what
-- is still missing, which list it is on and what it costs. Cheap: run again
-- on every bag change while the Checklist is open.
--   m.list: "ah" (nothing drops or sells it), "vendor", "loot" (drops on the way), "quest" (quests give it)
--   m.done: held in full, or ticked off by hand (BiSPathChar.shopDone)
function BP.RefreshMaterials(data)
	if not data then return end
	local ticked = BP.Settings().shopDone or {}
	data.money.vendor, data.money.ah, data.money.unpriced = data.money.items or 0, 0, 0
	for _, m in ipairs(data.materials) do
		m.have = have(m.item)
		m.list = (m.way == "ah" and "ah") or (m.way == "vendor" and "vendor") or (m.way == "quest" and "quest") or "loot"
		m.ticked = ticked[m.item] and true or false
		m.left = (m.ticked and 0) or math.max(0, m.count - m.have)
		m.done = m.left == 0
		m.cost, m.ahEach = nil, nil
		if m.list == "vendor" then
			local p = vendorPrice(m.item)
			if p then m.cost = p * m.left end
		else
			-- Loot can be bought too: show the Auction House price when Polestar knows one.
			local p = ahPrice(m.item, math.max(m.left, 1))
			if p then m.ahEach = p / math.max(m.left, 1); m.cost = (m.left > 0) and p or 0 end
		end
		if m.left > 0 then
			if m.list == "vendor" then
				if m.cost then data.money.vendor = data.money.vendor + m.cost else data.money.unpriced = data.money.unpriced + 1 end
			elseif m.list == "ah" then
				if m.cost then data.money.ah = data.money.ah + m.cost else data.money.unpriced = data.money.unpriced + 1 end
			end
		end
	end
	table.sort(data.materials, function(a, b)
		if a.done ~= b.done then return not a.done end
		return (a.name or "") < (b.name or "")
	end)
end

BP.Have = have

---------------------------------------------------------------------------
-- Quests to have before your runs
---------------------------------------------------------------------------

-- Every quest still to do in the plan's picks (their chains, from Polestar's
-- progress), by the dungeon or raid their objectives are in: so you take
-- them all before a run, not one at a time. -> { places = { { key, name,
-- kind ("dungeon" | "raid" | "world"), quests = { { id, title, state ("log"
-- in your log, "open" yours to take now, "later" after an earlier step),
-- giver, zone, picks = { itemId } } }, runs (a plan pick drops there) } },
-- open (to take now), log (in your log) }.
local STATE_ORDER = { log = 1, open = 2, later = 3 }
function BP.QuestsBeforeRuns(plan)
	local out = { places = {}, open = 0, log = 0 }
	if not (plan and plan.slots) then return out end
	local L = Polestar and Polestar.Lookup
	local C = codex()
	local byPlace, byQuest = {}, {}
	local function placeFor(inst)
		local key = inst and inst.key or "world"
		local p = byPlace[key]
		if not p then
			p = { key = key, name = inst and inst.name or "Elsewhere", kind = inst and (inst.kind == "raid" and "raid" or "dungeon") or "world",
				quests = {}, runs = false }
			byPlace[key] = p
			out.places[#out.places + 1] = p
		end
		return p
	end
	for _, e in ipairs(plan.slots) do
		local id = e.pick and e.pick.id
		local src = e.src
		local row = src and src.row
		if id and not e.have and row then
			-- A pick that drops in a dungeon: its run.
			local bkey = src.bundle and type(src.bundle.key) == "string" and src.bundle.key:match("^i:(.+)$")
			local inst = (row.instance or bkey) and C and C.Instance and C.Instance(row.instance or bkey)
			if inst then placeFor(inst).runs = true end
			-- A quest pick: its chain's quests still to do.
			local q = row.type == "quest" and row.src and row.src.quest
			if q and L and L.ChainProgress then
				local ok, prog = pcall(L.ChainProgress, q)
				for _, st in ipairs(ok and type(prog) == "table" and type(prog.quests) == "table" and prog.quests or {}) do
					if st.state ~= "done" and st.id then
						local known = byQuest[st.id]
						if known then
							local dup = false
							for _, p in ipairs(known.picks) do if p == id then dup = true end end
							if not dup then known.picks[#known.picks + 1] = id end
						else
							local where = BP.QuestInstance and BP.QuestInstance(st.id)
							local step = BP.Sets and BP.Sets.Step and BP.Sets.Step(st.id, st.title, st.state) or {}
							local state = (st.state == "log" and "log") or (st.state == "open" and "open") or "later"
							local entry = { id = st.id, title = st.title or step.title or ("Quest " .. st.id), state = state,
								giver = step.npc, zone = step.zone, picks = { id } }
							byQuest[st.id] = entry
							local p = placeFor(where)
							p.quests[#p.quests + 1] = entry
							if state == "open" then out.open = out.open + 1 elseif state == "log" then out.log = out.log + 1 end
						end
					end
				end
			end
		end
	end
	for _, p in ipairs(out.places) do
		table.sort(p.quests, function(a, b)
			if STATE_ORDER[a.state] ~= STATE_ORDER[b.state] then return STATE_ORDER[a.state] < STATE_ORDER[b.state] end
			return tostring(a.title) < tostring(b.title)
		end)
		local n = 0
		for _, qe in ipairs(p.quests) do if qe.state ~= "later" then n = n + 1 end end
		p.now = n
	end
	-- Places with quests to take (or in your log) now first, wherever they are;
	-- then the runs whose quests open later, the rest of the world last.
	table.sort(out.places, function(a, b)
		if (a.now > 0) ~= (b.now > 0) then return a.now > 0 end
		if (a.kind == "world") ~= (b.kind == "world") then return b.kind == "world" end
		return tostring(a.name) < tostring(b.name)
	end)
	return out
end
