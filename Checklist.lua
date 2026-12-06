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

BP.Reagents = function(item, spell) return reagentsFor(item, spell) end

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

-- How an item is had: "loot" (drops or objects), "vendor", or "ah" (nothing
-- drops or sells it: the Auction House, or fishing and crafting).
local function wayOf(item)
	local C = codex()
	local rec = C and C.Item(item)
	local loot, vendor = false, false
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "drop" or s.type == "object" or s.type == "container" then loot = true
		elseif s.type == "vendor" then vendor = true end
	end
	if vendor then return "vendor" end
	if loot then return "loot" end
	return "ah"
end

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
	}
	local matIndex, seenObjective = {}, {}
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
						material(g.item, g.itemName, g.count, "buy")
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
--   m.list: "ah" (nothing drops or sells it), "vendor", "loot" (drops on the way)
--   m.done: held in full, or ticked off by hand (BiSPathChar.shopDone)
function BP.RefreshMaterials(data)
	if not data then return end
	local ticked = BP.Settings().shopDone or {}
	data.money.vendor, data.money.ah, data.money.unpriced = data.money.items or 0, 0, 0
	for _, m in ipairs(data.materials) do
		m.have = have(m.item)
		m.list = (m.way == "ah" and "ah") or (m.way == "vendor" and "vendor") or "loot"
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
