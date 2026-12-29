-- BiS Path's dungeon journal: the main window's Dungeons tab. The dungeons
-- and raids your plan runs (a pick drops there, a pick's quest chain has a
-- step inside, or a pick's quest asks for something that drops there), the
-- one you're in, and one opened from elsewhere; boss by boss, the plan's
-- picks first, then the other upgrades. Every drop of every dungeon is
-- Forever Leveling BiS's Dungeon loot page: "Open FLBiS" opens it.
--
-- Left: a search well, Your runs | Sets, then the list. Right: the one
-- chosen, its bosses as list headers and their drops as rows.
local _, ns = ...
local BP = ns.BP

local J = {}
BP.Journal = J

local K
local page, ui
local state = { kind = "plan", sel = nil, query = nil, extra = nil }
J.state = state -- for tests

local LIST_W, HEAD_H, INSET, GUTTER, TEXT_X = 232, 30, 16, 16, 44
local DROP_H, COL_FIT, COL_CHANCE, CHEV_W = 42, 120, 90, 20 -- a drop's row; its columns' widths
local MAX_HITS = 200 -- search rows shown at most

local function codex() return Polestar and Polestar.Codex end
local function Sets_Have(id) return BP.Sets and BP.Sets.Have(id) end
local function level() return UnitLevel("player") or 1 end

-- A wash (hover, selected, divider): ink at the look's alpha.
local function wash(t, name) return BP.Wash(t, name) end
local function legible(r, g, b) return BP.Legible(r, g, b) end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------

-- The level its gear is for: the middle required level of its drops (the
-- Codex's ranges can run to 60 for a late quest, so "22-60" Blackfathom
-- Deeps isn't a level-56 dungeon). Cached per instance.
local gearLevel = {}
function J.GearLevel(rec)
	if gearLevel[rec.key] ~= nil then return gearLevel[rec.key] or nil end
	local IDB = Polestar and Polestar.ItemDB
	local reqs = {}
	for _, b in ipairs(rec.bosses or {}) do
		for _, id in ipairs(b.items or {}) do
			local it = IDB and IDB.Get and IDB.Get(id)
			if it and BP.INV_GROUP[it.inv] and (it.req or 0) > 0 then reqs[#reqs + 1] = it.req end
		end
	end
	table.sort(reqs)
	local mid = reqs[math.floor((#reqs + 1) / 2)]
	gearLevel[rec.key] = mid or false
	return mid
end

-- Every instance of a kind ("dungeon" or "raid"), sorted: those for your
-- level first, then by the level of their gear, then the rest by name.
-- Each: the Codex record plus `yours`: you can go in, and its gear is
-- within six levels of yours.
function J.Instances(kind)
	local C = codex()
	if not (C and C.Each and C.Instance) then return {} end
	local out, lv = {}, level()
	C.Each("instance", function(key)
		local r = C.Instance(key)
		-- (raids Forever doesn't have: Molten Core, Blackwing Lair, ... left out)
		if r and ((kind == "raid") == (r.kind == "raid")) and not (BP.Forever and BP.Forever.InstanceGone(key)) then
			-- The Codex's levels: the least to go in, then the range it's for
			-- (as Polestar's Lookup shows it).
			local L = r.levels
			local lo, hi = L and (L[2] or L[1]), L and (L[3] or L[#L])
			local gear = J.GearLevel(r)
			local yours
			if gear then yours = lv >= (L and L[1] or 0) and math.abs(gear - lv) <= 6
			else yours = (lo and hi and lv >= lo and lv <= hi) or false end
			out[#out + 1] = { rec = r, lo = lo, hi = hi, entry = L and L[1] or nil, gear = gear, yours = yours }
		end
	end)
	table.sort(out, function(a, b)
		if a.yours ~= b.yours then return a.yours end
		local la, lb = a.gear or a.lo, b.gear or b.lo
		if (la ~= nil) ~= (lb ~= nil) then return la ~= nil end
		if la and lb and la ~= lb then return la < lb end
		return tostring(a.rec.name) < tostring(b.rec.name)
	end)
	return out
end

-- The places your plan runs: instance key -> { [pick id] = true }. A pick
-- that drops there (its source's instance, or its boss's), a pick whose
-- quest chain has a step inside (Nekrum's Medallion, in Zul'Farrak, for
-- Saving Sharpbeak), or a pick whose quest asks for an item that drops there
-- (the Devout Skirt, for the Virtuous Skirt). Cached per plan, and again
-- once the trash is read.
local planKeysCache = setmetatable({}, { __mode = "k" })
function J.PlanKeys()
	local plan = BP.LastPlan
	if not plan then return {} end
	local ready = J.TrashReady() and true or false
	-- Which hand-in pieces you hold: one looted, and its run isn't for it any more.
	local M0 = BP.Moments
	local held = (M0 and M0.HeldSig) and M0.HeldSig() or ""
	local c = planKeysCache[plan]
	if c and c.ready == ready and c.held == held then return c.keys end
	-- keys[instance][pick] = the part it's from (its wing's order), or 0:
	-- somewhere in the place (a chain's step, trash).
	local keys, C = {}, codex()
	local function add(key, id, part)
		if not (key and id) then return end
		keys[key] = keys[key] or {}
		local had = keys[key][id]
		if not had or had == 0 then keys[key][id] = part or 0 end
	end
	local function partOf(inst, npc)
		local rec = inst and npc and C and C.Instance and C.Instance(inst)
		for _, b in ipairs(rec and rec.bosses or {}) do
			if b.npc == npc then
				local w = J.WingOf(rec, b)
				return w and w[1] or nil
			end
		end
	end
	for _, e in ipairs(plan.slots or {}) do
		if e.pick and not e.have and e.src then
			local row = e.src.row or {}
			local inst = row.instance
			if not inst and row.src and row.src.npc and C and C.Npc then
				local npc = C.Npc(row.src.npc)
				inst = npc and npc.instance
			end
			add(inst, e.pick.id, partOf(inst, row.src and row.src.npc))
			if e.src.dungeonStep then add(e.src.dungeonStep.key, e.pick.id) end
		end
	end
	local M = BP.Moments
	if M and M.StillNeeded then
		for _, kind in ipairs({ "dungeon", "raid" }) do
			for _, en in ipairs(J.Instances(kind)) do
				for _, b in ipairs(en.rec.bosses or {}) do
					local w = J.WingOf(en.rec, b)
					for _, id in ipairs(J.BossItems(b)) do add(en.rec.key, M.StillNeeded(id), w and w[1]) end
				end
				local t = ready and J.Trash(en.rec)
				for _, id in ipairs(t and t.items or {}) do add(en.rec.key, M.StillNeeded(id)) end
			end
		end
	end
	planKeysCache[plan] = { ready = ready, held = held, keys = keys }
	return keys
end

-- The list: the place you're in, your plan's runs, and one opened from
-- elsewhere (BP.OpenJournal: Onyxia's Lair for her attunement), in that
-- order; each as J.Instances has it, with `picks` (how many of your plan's
-- picks it's for), `group` (its heading), `key` and `name`. A place in parts
-- (Blackrock Spire's Lower and Upper, Stratholme's sides, Dire Maul's wings)
-- lists each part your picks come from on its own (`part`: { wing, bosses });
-- picks from somewhere in the place (a chain's step, trash) keep the whole.
local GROUP_ORDER = { here = 1, plan = 2, opened = 3 }
local GROUP_LABEL = { here = "You're here", plan = "Your plan's runs", opened = "Opened", raids = "Forever's raids" }

-- The Raids view: every raid Forever has, boss by boss. Polestar's (Onyxia's
-- Lair) with the loot Forever added that its data lacks, and Forever's own
-- (Hyjal Summit, the Barrow Deeps) from Forever Leveling BiS's answers
-- (RaidLoot.lua): their bosses are the drops' NPCs. Cached per probe count.
local raidList, raidListN
function J.RaidList()
	local RL = BP.RaidLoot
	local n = RL and RL.Count() or 0
	if raidList and raidListN == n then return raidList end
	-- The Forever drops by instance key, then boss name.
	local extra, order = {}, {}
	for _, id in ipairs(RL and RL.Ids() or {}) do
		for _, row in ipairs(RL.Rows(id)) do
			local inst = row.src and row.src.raidInst
			if inst then
				local e = extra[inst.key]
				if not e then e = { inst = inst, bosses = {}, byName = {} }; extra[inst.key] = e; order[#order + 1] = inst.key end
				local b = e.byName[row.label]
				if not b then b = { name = row.label, npc = row.src.npc, items = {} }; e.byName[row.label] = b; e.bosses[#e.bosses + 1] = b end
				b.items[#b.items + 1] = id
			end
		end
	end
	local out, seen = {}, {}
	for _, e in ipairs(J.Instances("raid")) do
		local key = e.rec.key
		local x = extra[key]
		if x then
			-- Polestar's bosses, a copy, with Forever's added loot joined to its boss.
			local rec = setmetatable({ bosses = {} }, { __index = e.rec })
			local byName = {}
			for _, b in ipairs(e.rec.bosses or {}) do
				local nb = { name = b.name, npc = b.npc, items = {} }
				for _, id in ipairs(J.BossItems(b)) do nb.items[#nb.items + 1] = id end
				rec.bosses[#rec.bosses + 1] = nb
				byName[b.name] = nb
			end
			for _, b in ipairs(x.bosses) do
				local into = byName[b.name]
				if into then for _, id in ipairs(b.items) do into.items[#into.items + 1] = id end
				else rec.bosses[#rec.bosses + 1] = b end
			end
			e = setmetatable({ rec = rec }, { __index = e })
		end
		seen[key] = true
		e.key, e.name, e.group, e.picks = key, e.rec.name, "raids", 0
		out[#out + 1] = e
	end
	for _, key in ipairs(order) do
		if not seen[key] then
			local x = extra[key]
			local rec = { key = key, name = x.inst.name, kind = "raid", bosses = x.bosses }
			out[#out + 1] = { rec = rec, key = key, name = rec.name, group = "raids", picks = 0, gear = 60, yours = true }
		end
	end
	-- Your plan's picks in each.
	local keys = J.PlanKeys()
	for _, e in ipairs(out) do
		local c = 0
		for _ in pairs(keys[e.key] or {}) do c = c + 1 end
		if c == 0 then
			local P = BP.LastPlan
			for _, en in ipairs(P and P.slots or {}) do
				local src = en.pick and en.src
				if src and not en.have and src.kind == "raids" and src.bundle and src.bundle.name == e.name then c = c + 1 end
			end
		end
		e.picks = c
	end
	raidList, raidListN = out, n
	return out
end
function J.ForgetRaids() raidList = nil end
function J.PlanInstances()
	local keys = J.PlanKeys()
	local M = BP.Moments
	local here = M and M.Instance and M.Instance()
	local hereKey = here and here.key
	-- In a place in parts, the part you're in (Moments.PartHere) is "here".
	local herePart = here and M.PartHere and M.PartHere(here)
	local out, n = {}, 0
	for _, kind in ipairs({ "dungeon", "raid" }) do
		for _, e in ipairs(J.Instances(kind)) do
			local key = e.rec.key
			local wings = J.Wings(e.rec)
			local byPart, whole = {}, 0
			for _, part in pairs(keys[key] or {}) do
				if wings and part ~= 0 then byPart[part] = (byPart[part] or 0) + 1 else whole = whole + 1 end
			end
			local partHere = key == hereKey and herePart and herePart[1] or nil
			for _, g in ipairs(wings or {}) do
				local c = g.wing and byPart[g.wing[1]]
				local isHere = g.wing and g.wing[1] == partHere
				if c or isHere then
					n = n + 1
					local pe = setmetatable({ part = g, picks = c or 0, group = isHere and "here" or "plan", order = n,
						key = key .. "#" .. g.wing[1], name = e.rec.name .. ": " .. g.wing[2] }, { __index = e })
					out[#out + 1] = pe
				end
			end
			local group = (key == hereKey and not partHere and "here") or (whole > 0 and "plan") or (key == state.extra and "opened") or nil
			if group then
				n = n + 1
				e.picks, e.group, e.order, e.key, e.name, e.part = whole, group, n, key, e.rec.name, nil
				out[#out + 1] = e
			end
		end
	end
	table.sort(out, function(a, b)
		if a.group ~= b.group then return GROUP_ORDER[a.group] < GROUP_ORDER[b.group] end
		return a.order < b.order
	end)
	return out
end

-- Trash: what a place's other mobs (not its bosses) drop. The Codex keeps
-- drops on the items (each source names its mob and instance), so the index
-- is built from them once a session: first the items worth a look, cheaply
-- (green or better, gear your class wears: from the names list and Polestar's
-- item data), then those decoded a few dozen a frame, keeping the drops from
-- a place's non-boss mobs at 1% or better (the plan's floor: world drops at a
-- hundredth of a percent are no lead).
-- instance key -> { [itemId] = { npc, mob, chance } }
local trash, building, waiting = nil, false, {}
local bossExtra = {}

-- A boss's drops: the Codex's list (30 at most), then the ones its items'
-- own sources name that the list leaves out (once the index is read).
-- Cached per boss record.
local bossCache = setmetatable({}, { __mode = "k" })
function J.BossItems(boss)
	if not boss then return {} end
	local more = boss.npc and bossExtra[boss.npc]
	local c = bossCache[boss]
	if c and c.more == more then return c.items end
	local items, seen = {}, {}
	for _, id in ipairs(boss.items or {}) do if not seen[id] then seen[id] = true; items[#items + 1] = id end end
	if more then
		local add = {}
		for id in pairs(more) do if not seen[id] then add[#add + 1] = id end end
		table.sort(add)
		for _, id in ipairs(add) do items[#items + 1] = id end
	end
	bossCache[boss] = { more = more, items = items }
	return items
end
local BUDGET = 3 -- ms of work a frame: Forever allows an add-on about 500ms a second in all, the rest of BiS Path needs its share
function J.TrashReady() return trash ~= nil end
function J.ForgetTrash() if not building then trash = nil end end
function J.BuildTrash(done)
	if trash then if done then done() end return end
	if done then waiting[#waiting + 1] = done end
	if building then return end
	local C = codex()
	local IDB = Polestar and Polestar.ItemDB
	if not (C and C.Each and C.Item and C.Npc and IDB and IDB.Get) then return end
	building = true
	local _, classFile = UnitClass("player")
	-- Only the names list here (green or better): the rest a slice a frame.
	local ids = {}
	C.Each("item", function(id, _, quality) if (quality or 2) >= 2 then ids[#ids + 1] = id end end)
	local idx, i, isBoss = {}, 1, {}
	local extra = {} -- boss npc -> { [item] = true }: its drops, whatever their chance
	local min = BP.MIN_CHANCE or 1
	local clock = debugprofilestop
	-- One item: gear your class wears? Then its drops from a place's
	-- non-boss mobs at the floor or better.
	local function scan(id)
		local it = IDB.Get(id)
		if not (it and BP.INV_GROUP[it.inv] and BP.Usable(it, classFile, math.max(60, it.req or 0))) then return end
		local ok, rec = pcall(C.Item, id)
		-- How many mobs drop it: a world drop (dozens) at an unknown chance is
		-- no boss's loot; a boss's own drop has one or a few.
		local droppers = 0
		for _, src in ipairs(ok and rec and rec.sources or {}) do if src.type == "drop" then droppers = droppers + 1 end end
		for _, src in ipairs(ok and rec and rec.sources or {}) do
			if src.type == "drop" and src.instance and src.npc then
				if isBoss[src.npc] == nil then
					local okN, n = pcall(C.Npc, src.npc)
					isBoss[src.npc] = (okN and n and n.boss) and true or { name = okN and n and n.name or nil }
				end
			end
			-- A boss's drop: kept whatever its chance (the Codex lists 30 a boss:
			-- Ramstein's Animated Chain Necklace, chance unknown, falls off his).
			if src.type == "drop" and src.instance and src.npc and isBoss[src.npc] == true
				and ((src.chance or 0) >= min or ((src.chance == nil or src.chance <= 0) and droppers <= 3)) then
				extra[src.npc] = extra[src.npc] or {}
				extra[src.npc][id] = true
			end
			if src.type == "drop" and src.instance and src.npc and (src.chance or 0) >= min then
				local mob = isBoss[src.npc]
				if mob ~= true then
					local place = idx[src.instance] or {}
					idx[src.instance] = place
					local cur = place[id]
					if not cur or src.chance > cur.chance then place[id] = { npc = src.npc, mob = mob.name, chance = src.chance } end
				end
			end
		end
	end
	local function step()
		local t0 = clock and clock() or 0
		while i <= #ids do
			scan(ids[i])
			i = i + 1
			if clock and C_Timer and C_Timer.After and clock() - t0 > BUDGET and i <= #ids then
				C_Timer.After(0, step)
				return
			end
		end
		trash, building, bossExtra = idx, false, extra
		local cbs = waiting
		waiting = {}
		for _, cb in ipairs(cbs) do pcall(cb) end
	end
	step()
end

-- A place's trash as one boss-like group: its trash drops that aren't also
-- a boss's. { name = "Trash", trash = true, items = { id, ... },
-- npcOf = { [id] = npc }, mobOf = { [id] = name } }, or nil.
function J.Trash(rec)
	if not (trash and rec) then return nil end
	local place = trash[rec.key]
	if not place then return nil end
	local bossItem = {}
	for _, b in ipairs(rec.bosses or {}) do
		for _, id in ipairs(J.BossItems(b)) do bossItem[id] = true end
	end
	local items, npcOf, mobOf = {}, {}, {}
	for id, d in pairs(place) do
		if not bossItem[id] then
			items[#items + 1] = id
			npcOf[id], mobOf[id] = d.npc, d.mob
		end
	end
	if #items == 0 then return nil end
	table.sort(items)
	return { name = "Trash", trash = true, items = items, npcOf = npcOf, mobOf = mobOf }
end

-- An instance's level range in words: "10–21", or "Forever" for its own.
function J.Range(e)
	if e.lo and e.hi then return e.lo == e.hi and tostring(e.lo) or (e.lo .. "–" .. e.hi) end
	return e.rec.kind == "raid" and "Raid" or "Forever"
end

local SLOT = {
	head = "Head", neck = "Neck", shoulder = "Shoulder", back = "Back", chest = "Chest", wrist = "Wrist",
	hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket",
	w2h = "Two-hand", w1h = "One-hand", wmh = "Main hand", woh = "Off hand", shield = "Shield",
	held = "Off hand", ranged = "Ranged",
}

-- What a drop is for you: { id, slot, req, chance, fit = "up" | "spec" |
-- "no", up (the upgrade: pct, points, atLevel) }. "up": an upgrade (at any
-- level, judged as Moments does); "spec": gear you wear that your spec
-- values, no gain; "no": not gear, not for your class, or of no use to
-- your spec. Cached per level and plan.
local cache, cacheKey = {}, nil
-- Item data arrived (RaidLoot.lua): drops judged again.
function J.ForgetDrops() cache, cacheKey = {}, nil end
function J.Drop(id, npc)
	local key = level() .. ":" .. tostring(BP.LastPlan) .. ":" .. tostring(BP.Settings().minUpgrade)
	if key ~= cacheKey then cache, cacheKey = {}, key end
	local ck = id .. ":" .. tostring(npc)
	if cache[ck] then return cache[ck] end
	local it = BP.ItemRec(id)
	local group = it and BP.INV_GROUP[it.inv]
	-- (A Forever raid's piece for another class: "Classes: Mage".)
	if it and it.flb and BP.RaidLoot and not BP.RaidLoot.ClassOK(id) then group = nil end
	local d = { id = id, slot = group and (SLOT[group] or group) or nil, req = it and it.req or nil, fit = "no" }
	d.chance = BP.Moments and BP.Moments.ChanceOf and BP.Moments.ChanceOf(id, npc) or nil
	if group then
		local _, classFile = UnitClass("player")
		local usable = BP.Usable(it, classFile, math.max(level(), it.req or 0))
		if usable then
			local up = BP.Moments and BP.Moments.Judge and BP.Moments.Judge(id, 60)
			if up then d.fit, d.up = "up", up
			elseif BP.SpecScore and BP.SpecScore(id) then d.fit = "spec" end
		end
	end
	cache[ck] = d
	return d
end

-- The best raid item for some slot while Raids is off (the plan's "Next, from
-- a raid"): BiS once you raid. Cached per plan.
local raidBiSCache = setmetatable({}, { __mode = "k" })
function J.RaidBiS(id)
	local plan = BP.LastPlan
	if not plan then return false end
	local c = raidBiSCache[plan]
	if not c then
		c = {}
		for _, e in ipairs(plan.slots or {}) do
			local rn = e.raidNext and e.raidNext[1]
			if rn and rn.id then c[rn.id] = true end
		end
		raidBiSCache[plan] = c
	end
	return c[id] or false
end

-- A drop for your plan: its pick for a slot, or an item a pick's quest asks
-- for (a Tier 0.5 hand-in).
function J.ForPlan(d)
	local M = BP.Moments
	if M and M.StillNeeded and M.StillNeeded(d.id) then return true end
	if not (M and M.PlanRank) then return false end
	local _, picked = M.PlanRank(d.id)
	return picked and true or false
end

-- The drops shown: "up" (the default), your plan's then the other
-- upgrades; or "plan", your plan's only. Gear that's no gain, or not for
-- you, is FLBiS's (every drop, in its Dungeon loot). Kept between sessions.
function J.Show() return state.show or "up" end
function J.SetShow(v)
	state.show = (v == "plan") and "plan" or nil
	BP.Settings().journalShow = state.show
end
function J.Shows(d)
	if state.show == "plan" then return J.ForPlan(d) end
	return d.fit == "up" or J.ForPlan(d)
end

local function itemName(id)
	local C = codex()
	if C and C.Name then
		local ok, n = pcall(C.Name, "item", id)
		if ok and type(n) == "string" and n ~= "" then return n end
	end
	return K and K.itemName(id) or ("item " .. id)
end

-- Search: every drop whose name, boss or place has the words, as
-- { inst, boss, d } in list order, MAX_HITS at most. A place that matches
-- brings all its drops; so does a boss. Your runs only, unless `all` (where
-- a Tier 0.5 hand-in drops, asked from the Sets view): every place.
function J.Search(q, all)
	q = q and q:lower()
	local out = {}
	if not q or q == "" then return out end
	local places = {}
	if all then
		for _, kind in ipairs({ "dungeon", "raid" }) do
			for _, e in ipairs(J.Instances(kind)) do places[#places + 1] = e end
		end
	else
		places = J.PlanInstances()
	end
	do
		local trashDone = {}
		for _, e in ipairs(places) do
			local placeHit = tostring(e.name or e.rec.name):lower():find(q, 1, true) ~= nil
			local groups = {}
			for _, b in ipairs(e.part and e.part.bosses or e.rec.bosses or {}) do groups[#groups + 1] = b end
			local t = not trashDone[e.rec.key] and J.Trash(e.rec)
			trashDone[e.rec.key] = true
			if t then groups[#groups + 1] = t end
			for _, b in ipairs(groups) do
				local bossHit = placeHit or tostring(b.name):lower():find(q, 1, true) ~= nil
				for _, id in ipairs(b.trash and (b.items or {}) or J.BossItems(b)) do
					if bossHit or itemName(id):lower():find(q, 1, true) then
						local d = J.Drop(id, b.npcOf and b.npcOf[id] or b.npc)
						if J.Shows(d) then
							out[#out + 1] = { inst = e, boss = b, d = d }
							if #out >= MAX_HITS then return out end
						end
					end
				end
			end
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function segment(parent, label, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(24)
	b.bg = K.tex(b, "BACKGROUND", "panelAlt")
	b.bg:SetAllPoints()
	b.hl = wash(b:CreateTexture(nil, "HIGHLIGHT"), "hover")
	b.hl:SetAllPoints()
	b.label = K.text(b, "small", "textMuted", "CENTER")
	b.label:SetPoint("CENTER")
	b.label:SetText(label)
	b:SetWidth(b.label:GetStringWidth() + 22)
	function b:SetOn(on)
		self.bg:SetShown(on and true or false)
		self.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
	end
	b:SetScript("OnClick", onClick)
	b:SetOn(false)
	return b
end

-- Pools of rows in a scroll child, reused on every draw.
local function pool(parent, make)
	local p = { items = {}, n = 0 }
	function p:Reset() for _, it in ipairs(self.items) do it:Hide() end self.n = 0 end
	function p:Next()
		self.n = self.n + 1
		local it = self.items[self.n]
		if not it then it = make(parent); self.items[self.n] = it end
		it:Show()
		return it
	end
	return p
end

-- A list row (left): the name, its level range at the right; the chosen
-- one on the selected wash with a 2px accent bar at its edge.
local function makePlace(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(28)
	r.sel = wash(r:CreateTexture(nil, "BACKGROUND"), "selected")
	r.sel:SetAllPoints()
	r.bar = K.tex(r, "ARTWORK", "accent")
	r.bar:SetWidth(2)
	r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
	r.hl = wash(r:CreateTexture(nil, "HIGHLIGHT"), "hover")
	r.hl:SetAllPoints()
	r.name = K.text(r, "body", "textDim")
	r.name:SetPoint("LEFT", INSET, 0)
	r.name:SetPoint("RIGHT", -64, 0)
	r.range = K.text(r, "number", "textMuted", "RIGHT")
	r.range:SetPoint("RIGHT", -INSET, 0)
	r:SetScript("OnClick", function(self)
		if state.kind == "sets" then state.set = self.key else state.sel = self.key end
		state.open = nil
		J.Render()
	end)
	return r
end

-- A boss (or, searching, place · boss) header: the kill glyph in the gutter,
-- the name in the NPC colour, its count at the right, a hairline under it.
local function makeHead(parent)
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(HEAD_H)
	h.glyph = h:CreateTexture(nil, "ARTWORK")
	h.glyph:SetSize(14, 14)
	h.glyph:SetPoint("LEFT", GUTTER + 2, 0)
	h.label = K.text(h, "label", "npc")
	h.label:SetPoint("LEFT", TEXT_X, 0)
	h.label:SetPoint("RIGHT", -110, 0)
	h.count = K.text(h, "number", "textMuted", "RIGHT")
	h.count:SetPoint("RIGHT", -INSET, 0)
	h.rule = wash(h:CreateTexture(nil, "ARTWORK"), "divider")
	h.rule:SetHeight(1)
	h.rule:SetPoint("BOTTOMLEFT", INSET, 0); h.rule:SetPoint("BOTTOMRIGHT", -INSET, 0)
	return h
end

-- A wing of a dungeon in wings (Stratholme's two sides): its name, how you
-- get in, its upgrades at the right, an accent rule under it.
local WING_H = 40
local function makeWing(parent)
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(WING_H - 6)
	h.label = K.text(h, "heading", "text")
	h.label:SetPoint("BOTTOMLEFT", INSET, 6)
	h.sub = K.text(h, "small", "textMuted")
	h.sub:SetPoint("BOTTOMLEFT", h.label, "BOTTOMRIGHT", 10, 1)
	h.count = K.text(h, "small", "success", "RIGHT")
	h.count:SetPoint("BOTTOMRIGHT", -INSET, 7)
	h.rule = K.tex(h, "ARTWORK", "accent"); h.rule:SetHeight(1); h.rule:SetAlpha(0.4)
	h.rule:SetPoint("BOTTOMLEFT", INSET, 0); h.rule:SetPoint("BOTTOMRIGHT", -INSET, 0)
	return h
end

-- A boss's wing or part: Forever.lua's WINGS by NPC (Stratholme's sides,
-- Dire Maul's, Scarlet Monastery's), else KEY_PARTS by the key's bosses
-- (Blackrock Spire: Upper behind the Seal, Lower not). -> { order, name, how } or nil.
function J.WingOf(rec, boss)
	local F = BP.Forever
	if not (F and rec and boss) then return nil end
	local w = boss.npc and F.WINGS and F.WINGS[boss.npc]
	if w then return w end
	local kp, key = F.KEY_PARTS and F.KEY_PARTS[rec.key], F.KEYS and F.KEYS[rec.key]
	if kp and key and key.bosses then return key.bosses[boss.name or ""] and kp.inside or kp.outside end
	return nil
end

-- A place's bosses grouped by wing (J.WingOf): { { wing, bosses } } in the
-- wings' order, bosses no wing lists last; nil when it has no wings.
function J.Wings(rec)
	if not rec then return nil end
	local groups, list, any = {}, {}, false
	for _, b in ipairs(rec.bosses or {}) do
		local w = J.WingOf(rec, b)
		if w then any = true end
		local k = w and w[1] or 99
		if not groups[k] then groups[k] = { wing = w, bosses = {} }; list[#list + 1] = k end
		local g = groups[k].bosses
		g[#g + 1] = b
	end
	if not any then return nil end
	table.sort(list)
	local out = {}
	for _, k in ipairs(list) do out[#out + 1] = groups[k] end
	return out
end

-- A drop: its icon in the gutter, its name in its quality's colour over its
-- slot (and the level it's worn at), what it is for you, the drop chance.
local function makeDrop(parent)
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(DROP_H)
	r.hl = wash(r:CreateTexture(nil, "HIGHLIGHT"), "hover")
	r.hl:SetAllPoints()
	-- The item's icon in a frame of its quality's colour.
	r.frame = CreateFrame("Frame", nil, r)
	r.frame:SetSize(30, 30)
	r.frame:SetPoint("LEFT", GUTTER, 0)
	r.icon = r.frame:CreateTexture(nil, "ARTWORK")
	r.icon:SetPoint("TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	-- A BiS badge over the icon's corner: the slot's best (or, Raids off, the
	-- best raid item for the slot, what comes next).
	r.bis = CreateFrame("Frame", nil, r.frame)
	r.bis:SetSize(24, 12)
	r.bis:SetPoint("TOPLEFT", r.frame, "TOPLEFT", -6, 6)
	r.bis:SetFrameLevel((r.frame:GetFrameLevel() or 1) + 2)
	r.bis.bg = K.tex(r.bis, "BACKGROUND", "accent"); r.bis.bg:SetAllPoints()
	r.bis.label = K.text(r.bis, "caption", "onAccent", "CENTER"); r.bis.label:SetPoint("CENTER", 0, 0)
	r.bis.label:SetText("BiS")
	r.bis:Hide()
	r.name = K.text(r, "body", "text")
	r.name:SetPoint("TOPLEFT", r.frame, "TOPRIGHT", 12, 0)
	r.name:SetPoint("RIGHT", -(COL_CHANCE + COL_FIT + 24 + CHEV_W), 0)
	r.sub = K.text(r, "small", "textMuted")
	r.sub:SetPoint("BOTTOMLEFT", r.frame, "BOTTOMRIGHT", 12, 0)
	r.sub:SetPoint("RIGHT", -(COL_CHANCE + COL_FIT + 24 + CHEV_W), 0)
	r.fit = K.text(r, "number", "success", "RIGHT")
	r.fit:SetPoint("RIGHT", -(INSET + CHEV_W + COL_CHANCE), 0)
	r.chance = K.text(r, "number", "textMuted", "RIGHT")
	r.chance:SetPoint("RIGHT", -(INSET + CHEV_W), 0)
	-- It opens in place, as the tracker's rows do: the chevron says so.
	r.chev = r:CreateTexture(nil, "ARTWORK")
	r.chev:SetSize(12, 12)
	r.chev:SetPoint("RIGHT", -INSET + 2, 0)
	r.chev:SetVertexColor(BP.Color("textDim"))
	r:RegisterForClicks("LeftButtonUp")
	r:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.d.id)
		local d = self.d
		GameTooltip:AddLine(" ")
		if d.fit == "up" then
			local gain = BP.GainText({ gainPct = d.up.pct, newSlot = d.up.pct == nil, value = d.up.points })
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  An upgrade: " .. gain .. " " .. (d.slot or "")
				.. (d.up.atLevel and (" at level " .. d.up.atLevel) or ""), 1, 1, 1, true)
			local note = BP.GainNote and BP.GainNote({ gainPct = d.up.pct, newSlot = d.up.pct == nil })
			if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
			local need = BP.Moments and BP.Moments.NeededFor and BP.Moments.NeededFor(d.id)
			if need and BP.Sets and BP.Sets.Have and BP.Sets.Have(d.id) then
				GameTooltip:AddLine("You have it: keep it for the quest that makes it " .. itemName(need) .. ". No need to farm it again.", BP.Color("success"))
			elseif need then
				GameTooltip:AddLine("Your plan needs it: a quest takes it for " .. itemName(need) .. ".", BP.Color("accent"))
			end
			local below = not need and BP.Moments and BP.Moments.BelowPlan and BP.Moments.BelowPlan(d.id)
			if below then
				GameTooltip:AddLine("Your plan already goes for " .. itemName(below) .. " in this slot, which is better: no need to farm this one.", 0.85, 0.75, 0.4, true)
			end
		elseif d.fit == "spec" then
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  For your spec, but no gain over what you wear.", 0.7, 0.7, 0.7, true)
		else
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  Not for you: your class doesn't wear it, or your spec doesn't value it.", 0.7, 0.7, 0.7, true)
		end
		GameTooltip:AddLine("From " .. tostring(self.boss and self.boss.name or "a boss")
			.. (d.chance and string.format(", %.0f%% chance", d.chance) or ""), 0.7, 0.7, 0.7, true)
		if BP.Tracker and BP.Tracker.RankLine then BP.Tracker.RankLine(self.rank, self.picked) end
		if self.rank ~= 1 and J.RaidBiS(d.id) then
			GameTooltip:AddLine("Raid BiS: the best raid item for its slot, for when you raid (Raids is off in your plan).", BP.Color("accent"))
		end
		GameTooltip:AddLine("Click: open it here  ·  Shift-click: link it in chat", 0.6, 0.6, 0.6, true)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self)
		if IsShiftKeyDown and IsShiftKeyDown() then
			BP.LinkInChat(self.d.id)
			return
		end
		local key = self.d.id .. ":" .. tostring(self.boss and self.boss.npc)
		state.open = (state.open ~= key) and key or nil
		J.Render(true)
	end)
	return r
end

local function fillDrop(r, d, boss)
	r.d, r.boss = d, boss
	local isOpen = state.open == d.id .. ":" .. tostring(boss and boss.npc)
	r.chev:SetTexture(K.MEDIA .. (isOpen and "chevron-down" or "chevron-right"))
	r.icon:SetTexture(K.itemIcon(d.id))
	r.icon:SetDesaturated(d.fit == "no")
	local qr, qg, qb = K.itemColor(d.id)
	BP.Border(r.frame, qr, qg, qb, d.fit == "no" and 0.35 or 0.8)
	-- Your BiS (the plan's pick for its slot) or the runner-up, as the tracker marks them.
	local rank, picked
	if BP.Moments and BP.Moments.PlanRank then rank, picked = BP.Moments.PlanRank(d.id) end
	local raidBiS = rank ~= 1 and J.RaidBiS(d.id)
	r.bis:SetShown(rank == 1 or raidBiS or false)
	local tag = (rank == 1 and "BiS") or (raidBiS and "Raid BiS") or (rank == 2 and "2nd") or (picked and "Pick") or nil
	r.name:SetText(itemName(d.id) .. (tag and ("  " .. K.colored((picked or rank == 1) and "accent" or "textDim", tag)) or ""))
	r.rank, r.picked = rank, picked
	if d.fit == "no" then r.name:SetTextColor(BP.Color("textMuted")) else r.name:SetTextColor(legible(K.itemColor(d.id))) end
	local lv = level()
	r.sub:SetText((d.slot or "Not gear") .. ((d.req and d.req > lv) and ("  ·  level " .. d.req) or ""))
	if d.fit == "up" then
		r.fit:SetText(BP.GainText({ gainPct = d.up.pct, newSlot = d.up.pct == nil, value = d.up.points })
			.. (d.up.atLevel and ("  at " .. d.up.atLevel) or ""))
		-- Asked for by a pick's quest (a Tier 0.5 hand-in): it leads to that pick.
		-- Else worse than what your plan already goes for in that slot: dimmed, and why.
		local need = BP.Moments and BP.Moments.NeededFor and BP.Moments.NeededFor(d.id)
		local below = not need and BP.Moments and BP.Moments.BelowPlan and BP.Moments.BelowPlan(d.id)
		r.fit:SetTextColor(BP.Color((need and "accent") or (below and "textMuted") or "success"))
		if need then
			local held = BP.Sets and BP.Sets.Have and BP.Sets.Have(d.id)
			r.sub:SetText((r.sub:GetText() or "") .. K.colored(held and "textMuted" or "accent", (held and "  ·  yours, " or "  ·  ") .. "for your plan's " .. itemName(need)))
		elseif below then
			r.sub:SetText((r.sub:GetText() or "") .. K.colored("textMuted", "  ·  below your plan's " .. itemName(below)))
		end
	elseif BP.Moments and BP.Moments.NeededFor and BP.Moments.NeededFor(d.id) then
		-- No upgrade itself, but a pick's quest takes it.
		local need = BP.Moments.NeededFor(d.id)
		local held = BP.Sets and BP.Sets.Have and BP.Sets.Have(d.id)
		r.fit:SetText(held and "have it" or "hand-in"); r.fit:SetTextColor(BP.Color(held and "textMuted" or "accent"))
		r.sub:SetText((r.sub:GetText() or "") .. K.colored(held and "textMuted" or "accent", (held and "  ·  yours, " or "  ·  ") .. "for your plan's " .. itemName(need)))
	elseif d.fit == "spec" then
		r.fit:SetText("no gain"); r.fit:SetTextColor(BP.Color("textMuted"))
	else
		r.fit:SetText("not for you"); r.fit:SetTextColor(BP.Color("textMuted"))
	end
	local c = d.chance
	r.chance:SetText(not c and "" or (c < 0.1 and "<0.1%") or (c < 1 and string.format("%.1f%%", c)) or string.format("%.0f%%", c))
	r:SetAlpha(d.fit == "no" and 0.7 or 1)
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

function J.Build(p)
	K = BP.UIKit
	J.SetShow(BP.Settings().journalShow)
	page = p
	ui = {}
	J.ui = ui -- for tests and renders
	-- Left column: the search well, Dungeons | Raids, the list.
	local left = CreateFrame("Frame", nil, p)
	left:SetPoint("TOPLEFT", 0, 0); left:SetPoint("BOTTOMLEFT", 0, 0)
	left:SetWidth(LIST_W)
	local lbg = K.tex(left, "BACKGROUND", "sidebar")
	lbg:SetAllPoints()
	lbg:SetAlpha(0.6)
	local divider = wash(left:CreateTexture(nil, "ARTWORK"), "divider")
	divider:SetWidth(1)
	divider:SetPoint("TOPRIGHT"); divider:SetPoint("BOTTOMRIGHT")

	local box = CreateFrame("EditBox", nil, left)
	box:SetHeight(30)
	box:SetPoint("TOPLEFT", INSET, -INSET); box:SetPoint("TOPRIGHT", -INSET, -INSET)
	box:SetAutoFocus(false)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetTextInsets(30, 8, 0, 0)
	box:SetMaxLetters(40)
	local well = box:CreateTexture(nil, "BACKGROUND")
	well:SetColorTexture(0, 0, 0.02, 0.35)
	well:SetAllPoints()
	BP.Border(box, 1, 1, 1, 0.1)
	box.glyph = box:CreateTexture(nil, "ARTWORK")
	box.glyph:SetSize(13, 13); box.glyph:SetPoint("LEFT", 10, 0)
	box.glyph:SetTexture(K.MEDIA .. "search")
	box.glyph:SetVertexColor(BP.Color("textMuted"))
	box.hint = K.text(box, "label", "textMuted")
	box.hint:SetPoint("LEFT", 30, 0)
	box.hint:SetText("Items, bosses, places")
	box:SetScript("OnTextChanged", function(self)
		local t = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		self.hint:SetShown(t == "")
		local q = t ~= "" and t or nil
		if q ~= state.query then state.query, state.searchAll = q, nil; J.Render() end
	end)
	box:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	ui.search = box

	ui.kinds = {}
	local prev
	for _, k in ipairs({ { "plan", "Your runs" }, { "raids", "Raids" }, { "sets", "Sets" } }) do
		local b = segment(left, k[2], function()
			state.kind, state.sel, state.open = k[1], nil, nil
			J.Render()
		end)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -10) end
		b.key = k[1]
		ui.kinds[#ui.kinds + 1] = b
		prev = b
	end

	-- (Dungeons, Raids and Sets are the window's own tabs now: the buttons
	-- stay for the tests and slash commands, hidden, and the list moves up.)
	for _, b in ipairs(ui.kinds) do b:Hide() end
	local lscroll = K.scrollArea(left)
	lscroll:SetPoint("TOPLEFT", 0, -INSET - 30 - 10)
	lscroll:SetPoint("BOTTOMRIGHT", -1, 8)
	ui.lscroll = lscroll
	ui.places = pool(lscroll.child, makePlace)
	ui.groups = pool(lscroll.child, function(parent)
		local fs = K.text(parent, "small", "textMuted")
		return fs
	end)

	-- Right: the chosen place (or the search's hits), boss by boss.
	local right = CreateFrame("Frame", nil, p)
	right:SetPoint("TOPLEFT", LIST_W, 0); right:SetPoint("BOTTOMRIGHT", 0, 0)
	ui.title = K.text(right, "display", "text")
	ui.title:SetPoint("TOPLEFT", INSET + 4, -INSET - 2)
	ui.title:SetPoint("RIGHT", -360, 0)
	ui.sub = K.text(right, "small", "textDim")
	ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
	ui.sub:SetPoint("RIGHT", -360, 0)
	-- Every drop of every dungeon and raid: Forever Leveling BiS's Dungeon loot.
	ui.flbis = K.pill(right, "Open FLBiS", function() if BP.BisView then BP.BisView.OpenFLBiS() end end)
	ui.flbis:SetHeight(26)
	ui.flbis:SetWidth(ui.flbis.label:GetStringWidth() + 32)
	ui.flbis:SetPoint("TOPRIGHT", -INSET, -INSET)
	ui.flbis.tooltip = function(tt)
		tt:AddLine("Forever Leveling BiS")
		tt:AddLine("Every dungeon and raid, boss by boss, with every drop. This tab keeps to your plan's runs and your upgrades.", 0.7, 0.7, 0.7, true)
	end
	-- What a run's drops show: every upgrade (your picks first), or your plan's only.
	ui.shows = {}
	prev = ui.flbis
	for _, k in ipairs({ { "up", "All upgrades" }, { "plan", "Your plan" } }) do
		local b = segment(right, k[2], function() J.SetShow(k[1]); J.Render() end)
		b:SetPoint("RIGHT", prev, "LEFT", prev == ui.flbis and -12 or -2, 0)
		b.key = k[1]
		ui.shows[#ui.shows + 1] = b
		prev = b
	end
	-- Sets: every piece you don't have, pinned for the plan at once.
	ui.pinAll = K.pill(right, "Pin missing pieces", function()
		local set = ui.shownSet
		if not (set and BP.Sets) then return end
		local n = BP.Sets.PinMissing(set)
		BP.Print(n > 0 and ("Pinned " .. n .. (n == 1 and " piece" or " pieces") .. " of " .. set.name .. ". Optimizing your plan around them.")
			or ("Every piece of " .. set.name .. " is yours or pinned already."))
		J.Render(true)
	end)
	ui.pinAll:SetHeight(26)
	ui.pinAll:SetWidth(ui.pinAll.label:GetStringWidth() + 32)
	ui.pinAll:SetPoint("TOPRIGHT", -INSET, -INSET)
	ui.pinAll.tooltip = function(tt)
		tt:AddLine("Pin missing pieces")
		tt:AddLine("Pins each piece you don't have to its slot, then optimizes for level 60 (Pre-raid for a dungeon set, Raid BiS for a raid set): the plan, tracker and route go after them. Unpin one in its row.", 0.7, 0.7, 0.7, true)
	end
	ui.pinAll:Hide()
	-- Column headings, fixed over the list: what the two numbers are.
	local cols = CreateFrame("Frame", nil, right)
	cols:SetPoint("TOPLEFT", 0, -64); cols:SetPoint("TOPRIGHT", 0, -64)
	cols:SetHeight(26)
	ui.cols = cols
	local function colHead(textStr, rightX, justify)
		local fs = K.text(cols, "label", "textMuted", justify or "RIGHT")
		if justify == "LEFT" then fs:SetPoint("LEFT", rightX, 0) else fs:SetPoint("RIGHT", rightX, 0) end
		fs:SetText(textStr)
		return fs
	end
	colHead("Item", INSET, "LEFT")
	colHead("For you", -(INSET + CHEV_W + COL_CHANCE))
	colHead("Drop chance", -(INSET + CHEV_W))
	local rule = wash(right:CreateTexture(nil, "ARTWORK"), "divider")
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", INSET, -90); rule:SetPoint("TOPRIGHT", -INSET, -90)
	local rscroll = K.scrollArea(right)
	rscroll:SetPoint("TOPLEFT", 0, -91)
	rscroll:SetPoint("BOTTOMRIGHT", 0, 8)
	ui.rscroll = rscroll
	ui.heads = pool(rscroll.child, makeHead)
	ui.wings = pool(rscroll.child, makeWing)
	ui.drops = pool(rscroll.child, makeDrop)
	ui.empty = K.text(rscroll.child, "note", "textMuted", "CENTER")
	ui.empty:SetWordWrap(true)
	ui.empty:SetPoint("TOPLEFT", INSET, -24); ui.empty:SetPoint("RIGHT", rscroll.child, "RIGHT", -INSET, 0)
end

-- The chosen place: the one you're in, else the one picked, else the first
-- of the list (for your level).
local function hereKey()
	local M = BP.Moments
	local here = M and M.Instance and M.Instance()
	if not here then return nil end
	local p = M.PartHere and M.PartHere(here)
	return p and (here.key .. "#" .. p[1]) or here.key
end
-- You walked into another part: if the tab shows the place you're in (any
-- part of it), it shows the part you're in now.
function J.PartMoved()
	local now = hereKey()
	if not now then return end
	local inst = now:match("^[^#]+")
	if type(state.sel) == "string" and state.sel ~= now and state.sel:match("^[^#]+") == inst then
		state.sel = now
		J.Render()
	end
end
local function chosen(list)
	if not state.sel then state.sel = hereKey() end
	for _, e in ipairs(list) do if e.key == state.sel then return e end end
	-- A place asked for by its own key (you're in it, or opened from the Plan
	-- tab): its first entry.
	for _, e in ipairs(list) do if e.rec.key == state.sel then state.sel = e.key; return e end end
	state.sel = list[1] and list[1].key or nil
	return list[1]
end

local function drawList(list, sel)
	ui.places:Reset(); ui.groups:Reset()
	local y, lastGroup = 4, nil
	local body = ui.lscroll.child
	for _, e in ipairs(list) do
		if e.group ~= lastGroup then
			local g = ui.groups:Next()
			g:SetText(GROUP_LABEL[e.group] or "")
			g:ClearAllPoints(); g:SetPoint("TOPLEFT", INSET, -y - 6)
			y = y + 26
			lastGroup = e.group
		end
		local r = ui.places:Next()
		r.key = e.key
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
		local on = sel and e.key == sel.key
		r.sel:SetShown(on); r.bar:SetShown(on)
		r.name:SetText(e.name or e.rec.name)
		r.name:SetTextColor(BP.Color(on and "text" or "textDim"))
		-- How many of your picks it's for; else its levels.
		r.range:SetText((e.picks or 0) > 0 and (e.picks .. (e.picks == 1 and " pick" or " picks")) or J.Range(e))
		r.range:SetTextColor(BP.Color((e.picks or 0) > 0 and "accent" or "textMuted"))
		y = y + 28
	end
	body:SetHeight(math.max(1, y + 8))
	ui.lscroll:UpdateThumb()
end

-- One boss's drops under its header; returns the new y and the upgrades.
-- An open drop, under its row: what it is for you, who drops it and how
-- often, then Guide me (Polestar's guide to it, from that boss or mob, in a
-- tab of its own) and Link in chat, as the tracker's rows open. Returns y.
function J.Details(d, from, y)
	local p = ui.detail
	if not p then
		p = CreateFrame("Frame", nil, ui.rscroll.child)
		p.fit = K.text(p, "note", "textDim")
		p.fit:SetWordWrap(true)
		p.from = K.text(p, "note", "textDim")
		p.from:SetWordWrap(true)
		p.guide = K.primary(p, "Guide me", function()
			local o = ui.detail.open
			if o and BP.Tracker and BP.Tracker.ZoneGuide then
				BP.Tracker.ZoneGuide({ item = o.d.id, bossNpc = o.from and o.from.npc, title = o.from and o.from.name })
			end
		end, 100)
		p.guide:SetHeight(26)
		p.guide.tooltip = function(tt)
			tt:AddLine("Guide me")
			tt:AddLine("Polestar's guide to this item, from this boss or mob, in a new tab: the guide you are following stays.", 0.7, 0.7, 0.7, true)
		end
		p.link = K.pill(p, "Link in chat", function()
			local o = ui.detail.open
			if o then BP.LinkInChat(o.d.id) end
		end)
		p.link:SetHeight(26)
		p.link:SetWidth(p.link.label:GetStringWidth() + 32)
		-- A set's piece: pinned to its slot, Optimize plans for it.
		p.pin = K.pill(p, "Pin", function()
			local o, Sets = ui.detail.open, BP.Sets
			if not (o and Sets) then return end
			if Sets.Pinned(o.d.id) then
				Sets.Unpin(o.d.id)
			else
				Sets.Pin(o.d.id, false, ui.shownSet and ui.shownSet.kind)
			end
			J.Render(true)
		end)
		p.pin:SetHeight(26)
		p.pin.tooltip = function(tt)
			tt:AddLine("Pin to its slot")
			tt:AddLine("Optimize then plans this piece for its slot (over the best by score), and the tracker and route go after it. A plan for a lower level goes to level 60: Pre-raid for a dungeon set, Raid BiS for a raid set.", 0.7, 0.7, 0.7, true)
		end
		ui.detail = p
	end
	p.open = { d = d, from = from }
	local isSet = state.kind == "sets" and BP.Sets and BP.Sets.SlotKey(d.id)
	if isSet then
		p.pin.label:SetText(BP.Sets.Pinned(d.id) and "Unpin" or ("Pin to " .. BP.Sets.SlotLabel(isSet)))
		p.pin:SetWidth(p.pin.label:GetStringWidth() + 32)
	end
	p.pin:SetShown(isSet and true or false)
	local x = GUTTER + 30 + 12 -- the drop's name edge
	local paneW = math.max(ui.rscroll:GetWidth() or 0, ui.rscroll.child:GetWidth() or 0)
	local w = math.max(240, paneW - x - INSET - 8)
	p.fit:SetWidth(w); p.from:SetWidth(w)
	if d.fit == "up" then
		local note = BP.UnscoredNote and BP.UnscoredNote(d.id)
		p.fit:SetText("An upgrade: " .. BP.GainText({ gainPct = d.up.pct, newSlot = d.up.pct == nil, value = d.up.points })
			.. " " .. (d.slot or "") .. (d.up.atLevel and (", once you're level " .. d.up.atLevel) or "") .. "."
			.. (note and ("\n" .. K.colored("warning", note)) or ""))
		p.fit:SetTextColor(BP.Color("success"))
	elseif d.fit == "spec" then
		p.fit:SetText("For your spec, but no gain over what you wear.")
		p.fit:SetTextColor(BP.Color("textDim"))
	else
		p.fit:SetText("Not for you: your class doesn't wear it, or your spec doesn't value it.")
		p.fit:SetTextColor(BP.Color("textDim"))
	end
	local c = d.chance
	p.from:SetText("From " .. tostring(from and from.name or "a boss here")
		.. (c and (", " .. ((c < 1 and string.format("%.1f%%", c)) or string.format("%.0f%%", c)) .. " chance.") or "."))
	p:ClearAllPoints(); p:SetPoint("TOPLEFT", x, -y); p:SetPoint("RIGHT", ui.rscroll.child, "RIGHT", -INSET, 0)
	local h1 = p.fit:GetStringHeight()
	p.fit:ClearAllPoints(); p.fit:SetPoint("TOPLEFT", 0, 0)
	p.from:ClearAllPoints(); p.from:SetPoint("TOPLEFT", 0, -(h1 + 3))
	local th = h1 + 3 + p.from:GetStringHeight()
	p.guide:ClearAllPoints(); p.guide:SetPoint("TOPLEFT", 0, -(th + 10))
	if isSet then
		p.pin:ClearAllPoints(); p.pin:SetPoint("LEFT", p.guide, "RIGHT", 8, 0)
		p.link:ClearAllPoints(); p.link:SetPoint("LEFT", p.pin, "RIGHT", 8, 0)
	else
		p.link:ClearAllPoints(); p.link:SetPoint("LEFT", p.guide, "RIGHT", 8, 0)
	end
	p:SetHeight(th + 10 + 26)
	p:Show()
	return y + th + 10 + 26 + 14
end

local function drawBoss(boss, label, y, instKey)
	local h = ui.heads:Next()
	local drops, ups = {}, 0
	for _, id in ipairs(boss.trash and (boss.items or {}) or J.BossItems(boss)) do
		local d = J.Drop(id, boss.npcOf and boss.npcOf[id] or boss.npc)
		if d.fit == "up" then ups = ups + 1 end
		if J.Shows(d) then drops[#drops + 1] = d end
	end
	-- Your plan's first, then the upgrades by how much.
	local function order(d) return (J.ForPlan(d) and 0) or (d.fit == "up" and 1) or 2 end
	table.sort(drops, function(a, b)
		local ra, rb = order(a), order(b)
		if ra ~= rb then return ra < rb end
		if a.fit == "up" and (a.up.pct or 1e9) ~= (b.up.pct or 1e9) then return (a.up.pct or 1e9) > (b.up.pct or 1e9) end
		return a.id < b.id
	end)
	-- A boss with nothing for you isn't shown at all.
	if #drops == 0 then h:Hide() return y, ups, 0 end
	h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", ui.rscroll.child, "RIGHT", 0, 0)
	h.glyph:SetTexture(K.MEDIA .. (boss.trash and "icon-collect" or "icon-kill"))
	h.glyph:SetVertexColor(BP.Color("textDim"))
	-- A boss behind a door the instance's key opens (Upper Blackrock Spire's,
	-- Dire Maul's inner wings): the lock, and the key's name.
	local whole = BP.Sets and BP.Sets.Lock(instKey)
	local lock = whole and (whole.bosses or whole.wings) and not boss.trash and boss.npc and BP.Sets.Lock(instKey, boss.npc)
	if lock and not BP.Sets.HasKey(lock) then
		label = label .. "  " .. BP.InlineIcon("lock", 11, "warning") .. " " .. K.colored("warning", lock.name)
	end
	h.label:SetText(label)
	h.label:SetTextColor(BP.Color(boss.trash and "textDim" or "npc"))
	h.count:SetText(ups > 0 and (ups .. (ups == 1 and " upgrade" or " upgrades")) or (#drops == 0 and "nothing for you" or ""))
	h.count:SetTextColor(BP.Color(ups > 0 and "success" or "textMuted"))
	y = y + HEAD_H + 2
	for _, d in ipairs(drops) do
		local r = ui.drops:Next()
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", ui.rscroll.child, "RIGHT", 0, 0)
		local from = boss.trash and { name = boss.mobOf[d.id], npc = boss.npcOf[d.id] } or boss
		fillDrop(r, d, from)
		y = y + DROP_H
		if state.open == d.id .. ":" .. tostring(from.npc) then y = J.Details(d, from, y) end
	end
	return y + 10, ups, #drops
end

-- The upgrade path of a Tier 0.5 set (Sets.Path): an intro, then a card a
-- stage: the Dungeon Set 1 pieces it takes -> the Tier 0.5 pieces it gives,
-- its status and Guide me, and a checklist (the side chain before it, each
-- piece and material to bring with your count, the turn-in).
local ICON, PAIR_H, CARD_X = 28, 40, 40 -- a pair row; the card's text edge (after the timeline gutter)
local DISC = 24

-- One side of an "X turns into Y" row: the item's icon in its quality's
-- frame, its name in that colour, a line under it.
local function makeSide(parent, isFrom)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(ICON)
	b.frame = CreateFrame("Frame", nil, b)
	b.frame:SetSize(ICON, ICON); b.frame:SetPoint("LEFT", 0, 0)
	b.icon = b.frame:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1); b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.tick = b.frame:CreateTexture(nil, "OVERLAY")
	b.tick:SetSize(14, 14); b.tick:SetPoint("BOTTOMRIGHT", 4, -4)
	b.tick:SetTexture(K.MEDIA .. "check")
	b.tick:SetVertexColor(BP.Color("success"))
	b.name = K.text(b, "body", "text")
	b.name:SetPoint("TOPLEFT", b.frame, "TOPRIGHT", 10, 1); b.name:SetPoint("RIGHT", b, "RIGHT", 0, 0)
	b.name:SetWordWrap(false)
	b.sub = K.text(b, "small", "textMuted")
	b.sub:SetPoint("BOTTOMLEFT", b.frame, "BOTTOMRIGHT", 10, -1); b.sub:SetPoint("RIGHT", b, "RIGHT", 0, 0)
	b.sub:SetWordWrap(false)
	b.isFrom = isFrom
	b:SetScript("OnEnter", function(self)
		if not self.id then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.id)
		GameTooltip:AddLine(" ")
		if self.isFrom then
			GameTooltip:AddLine(self.have and "Yours: you hand it in at this stage (it's used up)." or "Handed in at this stage. Click: where it drops.", 0.7, 0.7, 0.7, true)
		else
			GameTooltip:AddLine("What this stage gives you.", 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self)
		if not (self.isFrom and self.id) then return end
		-- Where it drops: the Dungeons tab's search for it.
		state.kind, state.query, state.open, state.searchAll = "plan", itemName(self.id), nil, true
		if ui.search then ui.search:SetText(state.query) end
		J.Render()
	end)
	return b
end

local function fillSide(b, id, sub, have)
	b.id, b.have = id, have
	b.icon:SetTexture(K.itemIcon(id))
	local qr, qg, qb = K.itemColor(id)
	BP.Border(b.frame, qr, qg, qb, 0.85)
	b.name:SetText(itemName(id))
	b.name:SetTextColor(legible(K.itemColor(id)))
	b.sub:SetText(sub)
	b.tick:SetShown(have and true or false)
	b:Show()
end

local STEP_H, STEP_DONE_H, TILE, GOLD_ICON = 40, 24, 22, "Interface\\MoneyFrame\\UI-GoldIcon"

local function makeStage(parent)
	local c = CreateFrame("Frame", nil, parent)
	-- The timeline: a disc with the stage's number, a line down to the next.
	c.line = K.tex(c, "BACKGROUND", "text")
	c.line:SetWidth(2); c.line:SetAlpha(0.12)
	c.line:SetPoint("TOP", c, "TOPLEFT", DISC / 2 + 2, -(DISC + 4)); c.line:SetPoint("BOTTOM", c, "BOTTOMLEFT", DISC / 2 + 2, -8)
	c.disc = c:CreateTexture(nil, "ARTWORK")
	c.disc:SetSize(DISC, DISC); c.disc:SetPoint("TOPLEFT", 2, -2)
	c.disc:SetTexture(K.MEDIA .. "disc-32")
	c.num = K.text(c, "label", "text", "CENTER")
	c.num:SetPoint("CENTER", c.disc, "CENTER", 0, 0)
	c.numTick = c:CreateTexture(nil, "OVERLAY")
	c.numTick:SetSize(14, 14); c.numTick:SetPoint("CENTER", c.disc, "CENTER")
	c.numTick:SetTexture(K.MEDIA .. "check")
	-- The card.
	c.card = CreateFrame("Frame", nil, c)
	c.card:SetPoint("TOPLEFT", CARD_X - 8, 0); c.card:SetPoint("BOTTOMRIGHT", 0, 0)
	c.bg = K.tex(c.card, "BACKGROUND", "panelAlt")
	c.bg:SetAllPoints()
	c.edge = K.tex(c.card, "ARTWORK", "accent")
	c.edge:SetWidth(2); c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
	c.title = K.text(c.card, "label", "text")
	c.title:SetPoint("TOPLEFT", 14, -9)
	c.where = K.text(c.card, "small", "textMuted")
	c.where:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -3)
	c.status = CreateFrame("Frame", nil, c.card)
	c.status:SetHeight(18); c.status:SetPoint("TOPRIGHT", -12, -10)
	c.status.bg = c.status:CreateTexture(nil, "BACKGROUND"); c.status.bg:SetAllPoints()
	c.status.label = K.text(c.status, "small", "text", "CENTER"); c.status.label:SetPoint("CENTER")
	c.guide = K.pill(c.card, "Guide me", function(self)
		local L = Polestar and Polestar.Lookup
		if L and L.Guide and self.quest then
			local gid = L.Guide("quest", self.quest)
			if not gid then BP.Print("Polestar has no guide for this stage.") end
		end
	end)
	c.guide:SetHeight(22); c.guide:SetWidth(c.guide.label:GetStringWidth() + 26)
	c.guide:SetPoint("RIGHT", c.status, "LEFT", -8, 0)
	c.guide.tooltip = function(tt)
		tt:AddLine("Guide me")
		tt:AddLine("Polestar's guide to this stage, the side chain before it too, in a tab of its own.", 0.7, 0.7, 0.7, true)
	end
	-- What the stage costs at a glance: gold, steps, a group.
	c.chips = K.text(c.card, "small", "textDim", "RIGHT")
	c.chips:SetPoint("TOPRIGHT", -12, -34)
	c.rule = K.tex(c.card, "ARTWORK", "text"); c.rule:SetHeight(1); c.rule:SetAlpha(0.07)
	-- Folded stages: one row that opens the steps.
	c.fold = CreateFrame("Button", nil, c.card)
	c.fold:SetHeight(26)
	c.fold.hl = c.fold:CreateTexture(nil, "HIGHLIGHT"); c.fold.hl:SetAllPoints(); c.fold.hl:SetColorTexture(1, 1, 1, 0.04)
	c.fold.chev = c.fold:CreateTexture(nil, "ARTWORK"); c.fold.chev:SetSize(10, 10); c.fold.chev:SetPoint("LEFT", 2, 0)
	c.fold.chev:SetVertexColor(BP.Color("accent"))
	c.fold.label = K.text(c.fold, "small", "accent"); c.fold.label:SetPoint("LEFT", 20, 0)
	c.fold:SetScript("OnClick", function(self)
		state.openStage = state.openStage or {}
		state.openStage[self.quest] = not self.open
		J.Render(true)
	end)
	c.pairs, c.steps = {}, {}
	return c
end

local function pairRow(c, i)
	local r = c.pairs[i]
	if not r then
		r = CreateFrame("Frame", nil, c.card)
		r:SetHeight(ICON)
		r.from = makeSide(r, true)
		r.to = makeSide(r, false)
		r.arrow = r:CreateTexture(nil, "ARTWORK")
		r.arrow:SetSize(16, 16); r.arrow:SetPoint("CENTER", r, "CENTER", 0, 0)
		r.arrow:SetTexture(K.MEDIA .. "chevron-right")
		r.arrow:SetVertexColor(BP.Color("accent"))
		r.from:SetPoint("LEFT", r, "LEFT", 0, 0); r.from:SetPoint("RIGHT", r.arrow, "LEFT", -12, 0)
		r.to:SetPoint("LEFT", r.arrow, "RIGHT", 12, 0); r.to:SetPoint("RIGHT", r, "RIGHT", 0, 0)
		c.pairs[i] = r
	end
	return r
end

-- One thing a step asks: the item's icon in its frame with your count
-- beside it, a kill's skull and count, or the gold.
local function makeAsk(parent)
	local t = CreateFrame("Button", nil, parent)
	t:SetSize(TILE, TILE)
	t.frame = CreateFrame("Frame", nil, t)
	t.frame:SetSize(TILE, TILE); t.frame:SetPoint("LEFT")
	t.icon = t.frame:CreateTexture(nil, "ARTWORK")
	t.icon:SetPoint("TOPLEFT", 1, -1); t.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	t.count = K.text(t, "number", "textMuted")
	t.count:SetPoint("LEFT", t.frame, "RIGHT", 4, 0)
	t:SetScript("OnEnter", function(self)
		local a = self.ask
		if not a then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if a.id then
			GameTooltip:SetItemByID(a.id)
			GameTooltip:AddLine(" ")
			if a.have then GameTooltip:AddLine(string.format("You have %d of %d", math.min(a.have, a.count), a.count), BP.Color(a.have >= a.count and "success" or "warning")) end
		elseif a.kill then
			GameTooltip:AddLine(a.kill .. (a.count > 1 and ("  x" .. a.count) or ""))
		elseif a.gold then
			GameTooltip:AddLine("Gold at the hand-in")
			GameTooltip:AddLine(BP.Money(a.gold), 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	t:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return t
end

local function fillAsk(t, a)
	t.ask = a
	local enough
	if a.id then
		t.icon:SetTexture(K.itemIcon(a.id)); t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		local qr, qg, qb = K.itemColor(a.id)
		BP.Border(t.frame, qr, qg, qb, 0.7)
		enough = a.have and a.have >= a.count
		t.count:SetText(a.have and (math.min(a.have, a.count) .. "/" .. a.count) or ("x" .. a.count))
	elseif a.kill then
		t.icon:SetTexture(K.MEDIA .. "icon-kill"); t.icon:SetTexCoord(0, 1, 0, 1)
		BP.Border(t.frame, 1, 1, 1, 0)
		t.count:SetText(a.count > 1 and ("x" .. a.count) or "")
	else
		t.icon:SetTexture(GOLD_ICON); t.icon:SetTexCoord(0, 1, 0, 1)
		BP.Border(t.frame, 1, 1, 1, 0)
		t.count:SetText(tostring(math.floor(a.gold / 10000)))
		t.count:SetTextColor(BP.Color("accent"))
	end
	if a.id or a.kill then t.count:SetTextColor(BP.Color(enough and "success" or "textMuted")) end
	t:SetWidth(TILE + 4 + t.count:GetStringWidth())
	t:Show()
	return t:GetWidth()
end

-- A chain step: a mark on the card's own small timeline (done, next, to do),
-- its title over who and where, what it asks at the right, and the way there.
local function stepRow(c, i)
	local r = c.steps[i]
	if not r then
		r = CreateFrame("Frame", nil, c.card)
		r.wash = K.tex(r, "BACKGROUND", "accent"); r.wash:SetAllPoints(); r.wash:SetAlpha(0.07)
		r.link = K.tex(r, "BACKGROUND", "text"); r.link:SetWidth(1); r.link:SetAlpha(0.14)
		r.link:SetPoint("TOP", r, "TOPLEFT", 9, 0); r.link:SetPoint("BOTTOM", r, "BOTTOMLEFT", 9, 0)
		r.mark = r:CreateTexture(nil, "ARTWORK"); r.mark:SetSize(14, 14)
		r.title = K.text(r, "body", "text"); r.title:SetWordWrap(false)
		r.sub = K.text(r, "small", "textMuted"); r.sub:SetWordWrap(false)
		r.go = CreateFrame("Button", nil, r)
		r.go:SetSize(22, 22); r.go:SetPoint("RIGHT", -4, 0)
		r.go.icon = r.go:CreateTexture(nil, "ARTWORK"); r.go.icon:SetSize(16, 16); r.go.icon:SetPoint("CENTER")
		r.go.icon:SetTexture(K.MEDIA .. "icon-goto")
		r.go:SetScript("OnClick", function(self)
			local st = self:GetParent().step
			if st and BP.PointAtQuest then BP.PointAtQuest(st.id, st.state, st.npc or st.title) end
		end)
		r.go:SetScript("OnEnter", function(self)
			self.icon:SetVertexColor(BP.Color("place"))
			local st = self:GetParent().step
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine("Show the way")
			if st and st.npc then GameTooltip:AddLine(st.npc .. (st.zone and (", " .. st.zone) or ""), 1, 1, 1) end
			GameTooltip:Show()
		end)
		r.go:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color(self.bright and "place" or "textMuted")); GameTooltip:Hide() end)
		r.asks = {}
		c.steps[i] = r
	end
	return r
end

local function fillStep(r, step, isNext, last)
	r.step = step
	local done = step.state == "done"
	r:SetHeight(done and STEP_DONE_H or STEP_H)
	r.wash:SetShown(isNext)
	r.link:SetShown(not last)
	r.mark:ClearAllPoints(); r.mark:SetPoint("CENTER", r, "LEFT", 9, 0)
	r.mark:SetTexture(K.MEDIA .. (done and "check" or isNext and "disc-16" or "ring"))
	r.mark:SetVertexColor(BP.Color(done and "success" or isNext and "accent" or "textMuted"))
	r.title:ClearAllPoints()
	r.title:SetText((step.turnIn and "Hand in: " or "") .. step.title)
	r.title:SetTextColor(BP.Color(done and "textMuted" or isNext and "accent" or "text"))
	r.sub:ClearAllPoints()
	-- Right to left: the way there, the gold, then each thing it asks.
	for _, t in ipairs(r.asks) do t:Hide() end
	r.go:SetShown(not done)
	r.go.bright = isNext
	r.go.icon:SetVertexColor(BP.Color(isNext and "place" or "textMuted"))
	local x = -32
	if not done then
		local list = {}
		for _, a in ipairs(step.asks) do list[#list + 1] = a end
		if step.gold and step.gold > 0 then list[#list + 1] = { gold = step.gold } end
		for n = #list, 1, -1 do
			local t = r.asks[n] or makeAsk(r)
			r.asks[n] = t
			local w = fillAsk(t, list[n])
			t:ClearAllPoints(); t:SetPoint("RIGHT", r, "RIGHT", x, 0)
			x = x - w - 14
		end
	end
	if done then
		r.title:SetPoint("LEFT", 24, 0)
		r.sub:Hide()
	else
		r.title:SetPoint("TOPLEFT", 24, -5)
		r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
		local where = (step.npc and (step.npc .. (step.zone and ("  ·  " .. step.zone) or "")) or step.zone or "")
		r.sub:SetText(where .. (step.group and ("  ·  " .. K.colored("warning", "Group")) or ""))
		r.sub:Show()
	end
	r.title:SetPoint("RIGHT", r, "RIGHT", x - 4, 0)
	r.sub:SetPoint("RIGHT", r, "RIGHT", x - 4, 0)
	r:Show()
end

local STATUS = { done = { "Done", "success" }, now = { "Next", "accent" }, later = { "Later", "textMuted" } }

local function chipText(st)
	local bits = {}
	local n = 0
	for _, step in ipairs(st.steps or {}) do if step.state ~= "done" then n = n + 1 end end
	if st.state ~= "done" then
		if (st.gold or 0) > 0 then bits[#bits + 1] = "|T" .. GOLD_ICON .. ":12:12|t " .. math.floor(st.gold / 10000) end
		if n > 0 then bits[#bits + 1] = "|T" .. K.MEDIA .. "icon-note:12:12|t " .. n .. (n == 1 and " step" or " steps") end
		if st.group then bits[#bits + 1] = "|T" .. K.MEDIA .. "icon-group:12:12|t " .. K.colored("warning", "Group") end
	end
	return table.concat(bits, "    ")
end

-- The intro: your piece -> a quest chain -> its Tier 0.5 piece, as icons.
local function makeFlow(p)
	p.flow = {}
	for i = 1, 3 do
		local n = CreateFrame("Frame", nil, p)
		n:SetSize(150, 56)
		n.frame = CreateFrame("Frame", nil, n)
		n.frame:SetSize(32, 32); n.frame:SetPoint("TOP")
		n.icon = n.frame:CreateTexture(nil, "ARTWORK")
		n.icon:SetPoint("TOPLEFT", 1, -1); n.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		n.label = K.text(n, "small", "textDim", "CENTER")
		n.label:SetPoint("TOP", n.frame, "BOTTOM", 0, -6)
		p.flow[i] = n
		if i < 3 then
			n.arrow = p:CreateTexture(nil, "ARTWORK")
			n.arrow:SetSize(14, 14); n.arrow:SetTexture(K.MEDIA .. "chevron-right")
			n.arrow:SetVertexColor(BP.Color("accent"))
		end
	end
end

-- On a Dungeon Set 1: "these pieces turn into <Tier 0.5 set>", its pieces
-- as icons either side of an arrow, and See how (that set's stage guide).
function J.DrawUpgradeLink(set, up, y)
	local body = ui.rscroll.child
	local b = ui.upLink
	if not b then
		b = CreateFrame("Button", nil, body)
		b:SetHeight(64)
		b.bg = K.tex(b, "BACKGROUND", "accent"); b.bg:SetAllPoints(); b.bg:SetAlpha(0.08)
		b.edge = K.tex(b, "ARTWORK", "accent"); b.edge:SetWidth(2); b.edge:SetPoint("TOPLEFT"); b.edge:SetPoint("BOTTOMLEFT")
		b.from = CreateFrame("Frame", nil, b); b.from:SetSize(36, 36); b.from:SetPoint("LEFT", 16, 0)
		b.from.icon = b.from:CreateTexture(nil, "ARTWORK"); b.from.icon:SetPoint("TOPLEFT", 1, -1); b.from.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		b.from.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.arrow = b:CreateTexture(nil, "ARTWORK"); b.arrow:SetSize(16, 16); b.arrow:SetPoint("LEFT", b.from, "RIGHT", 10, 0)
		b.arrow:SetTexture(K.MEDIA .. "chevron-right"); b.arrow:SetVertexColor(BP.Color("accent"))
		b.to = CreateFrame("Frame", nil, b); b.to:SetSize(36, 36); b.to:SetPoint("LEFT", b.arrow, "RIGHT", 10, 0)
		b.to.icon = b.to:CreateTexture(nil, "ARTWORK"); b.to.icon:SetPoint("TOPLEFT", 1, -1); b.to.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		b.to.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.title = K.text(b, "label", "text"); b.title:SetPoint("TOPLEFT", b.to, "TOPRIGHT", 16, -1)
		b.sub = K.text(b, "small", "textMuted"); b.sub:SetPoint("BOTTOMLEFT", b.to, "BOTTOMRIGHT", 16, 1)
		b.go = K.pill(b, "See how", function() if b.up then state.set = b.up.id; J.Render() end end)
		b.go:SetHeight(26); b.go:SetWidth(b.go.label:GetStringWidth() + 32); b.go:SetPoint("RIGHT", -14, 0)
		b.go:SetOn(true)
		b:SetScript("OnClick", function(self) if self.up then state.set = self.up.id; J.Render() end end)
		ui.upLink = b
	end
	b.up = up
	b:ClearAllPoints(); b:SetPoint("TOPLEFT", INSET, -y); b:SetPoint("RIGHT", body, "RIGHT", -INSET, 0)
	local f, t = set.items[1], up.items[1]
	local fr, fg, fb = K.itemColor(f)
	local tr, tg, tb = K.itemColor(t)
	b.from.icon:SetTexture(K.itemIcon(f)); BP.Border(b.from, fr, fg, fb, 0.85)
	b.to.icon:SetTexture(K.itemIcon(t)); BP.Border(b.to, tr, tg, tb, 0.85)
	b.title:SetText("Upgrades to " .. K.colored("accent", up.name))
	b.sub:SetText("Tier 0.5: trade these pieces in, four quest stages from level 58")
	b:Show()
	return y + 64 + 14
end

-- Forever's Tier 1, crafted (Tier1.lua): the all-in gold at the right; the
-- materials as chips (yours of what's needed, what's left to buy); the
-- patterns; then each piece with a crafted copy, yours or its share.
local CHIP_W, CHIP_H, PIECE_H = 100, 54, 30
local function itemTip(self)
	if not self.item then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetItemByID(self.item)
	if self.tip then self.tip(GameTooltip) end
	GameTooltip:Show()
end
local function iconFrame(parent, size)
	local f = CreateFrame("Button", nil, parent)
	f:SetSize(size, size)
	f.icon = f:CreateTexture(nil, "ARTWORK"); f.icon:SetPoint("TOPLEFT", 1, -1); f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f:SetScript("OnEnter", itemTip)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return f
end
local function setIcon(f, id)
	f.item = id
	f.icon:SetTexture(K.itemIcon(id))
	local r, g, b = K.itemColor(id)
	BP.Border(f, r, g, b, 0.85)
end
local function makeChip(parent)
	local c = CreateFrame("Frame", nil, parent)
	c:SetSize(CHIP_W, CHIP_H)
	c.bg = K.tex(c, "BACKGROUND", "panel"); c.bg:SetAllPoints()
	c.ic = iconFrame(c, 28); c.ic:SetPoint("TOPLEFT", 6, -6)
	c.n = K.text(c, "number", "text"); c.n:SetPoint("TOPLEFT", c.ic, "TOPRIGHT", 6, -1)
	c.of = K.text(c, "small", "textMuted"); c.of:SetPoint("TOPLEFT", c.n, "BOTTOMLEFT", 0, -2)
	c.gold = K.text(c, "small", "textDim"); c.gold:SetPoint("BOTTOMLEFT", 6, 5); c.gold:SetPoint("RIGHT", -4, 0)
	return c
end
local function makePiece(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetHeight(PIECE_H)
	r.ic = iconFrame(r, 24); r.ic:SetPoint("LEFT", 0, 0)
	r.name = K.text(r, "label", "text"); r.name:SetPoint("LEFT", r.ic, "RIGHT", 8, 0)
	r.state = K.text(r, "small", "textMuted", "RIGHT"); r.state:SetPoint("RIGHT", 0, 0)
	r.mats = K.text(r, "small", "textMuted"); r.mats:SetPoint("LEFT", r.name, "RIGHT", 10, 0); r.mats:SetPoint("RIGHT", r.state, "LEFT", -10, 0)
	return r
end
local function money(c) return BP.Money(c) end
function J.DrawCraftPlan(plan, y)
	local body = ui.rscroll.child
	local c = ui.craft
	if not c then
		c = CreateFrame("Frame", nil, body)
		c.bg = K.tex(c, "BACKGROUND", "panelAlt"); c.bg:SetAllPoints()
		c.edge = K.tex(c, "ARTWORK", "accent"); c.edge:SetWidth(2); c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
		c.title = K.text(c, "label", "text"); c.title:SetPoint("TOPLEFT", 16, -12); c.title:SetPoint("RIGHT", c, "RIGHT", -220, 0)
		c.sub = K.text(c, "small", "textMuted"); c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4); c.sub:SetPoint("RIGHT", c, "RIGHT", -220, 0)
		c.total = K.text(c, "title", "accent", "RIGHT"); c.total:SetPoint("TOPRIGHT", -16, -10)
		c.totalSub = K.text(c, "small", "textMuted", "RIGHT"); c.totalSub:SetPoint("TOPRIGHT", c.total, "BOTTOMRIGHT", 0, -3)
		c.chips, c.pieces = {}, {}
		c.matsHead = K.text(c, "small", "textMuted")
		c.piecesHead = K.text(c, "small", "textMuted")
		ui.craft = c
	end
	local w = math.max(300, (ui.rscroll:GetWidth() or 0) - 2 * INSET)
	c:ClearAllPoints(); c:SetPoint("TOPLEFT", INSET, -y); c:SetWidth(w)
	local craftable, left = 0, 0
	for _, p in ipairs(plan.pieces) do craftable = craftable + 1; if not p.have then left = left + 1 end end
	c.title:SetText("Craft Tier 1  " .. K.colored("textMuted", craftable .. " pieces have a crafted copy"))
	local prof = plan.profession or "a profession"
	local skillText = (plan.rank or 0) >= (plan.skill or 300) and K.colored("success", prof .. " " .. plan.rank .. ": yours to craft")
		or K.colored("warning", prof .. " " .. (plan.skill or 300) .. ((plan.rank or 0) > 0 and (" (you're " .. plan.rank .. ")") or ": a crafter, your materials"))
	c.sub:SetText("Item level 60 (the drop: 70)  ·  " .. skillText)
	if left == 0 then
		c.total:SetText(K.colored("success", "All yours"))
		c.totalSub:SetText("")
	else
		local open = plan.unpriced + plan.unread
		c.total:SetText(plan.gold > 0 and (money(plan.gold) .. (open > 0 and K.colored("warning", " +") or "")) or K.colored("warning", "Not priced yet"))
		c.totalSub:SetText("all in, for " .. left .. (left == 1 and " piece" or " pieces")
			.. (open > 0 and K.colored("warning", "  ·  " .. open .. " without a price") or ""))
	end
	local yy = 58
	-- The materials, then the patterns, as chips: a row, wrapping.
	local chips = {}
	for _, m in ipairs(plan.mats) do chips[#chips + 1] = { mat = m } end
	local pats, patGold, patHave, patNote = 0, 0, 0, nil
	for _, p in ipairs(plan.patterns) do
		pats = pats + 1
		if p.have then patHave = patHave + 1 elseif p.gold then patGold = patGold + p.gold end
		patNote = patNote or p.note
	end
	if pats > 0 then chips[#chips + 1] = { pattern = plan.patterns[1], n = pats, have = patHave, gold = patGold, note = patNote } end
	for _, ch in ipairs(c.chips) do ch:Hide() end
	if #chips > 0 then
		c.matsHead:ClearAllPoints(); c.matsHead:SetPoint("TOPLEFT", 16, -yy)
		c.matsHead:SetText("WHAT IT TAKES  " .. K.colored("textMuted", "yours / needed, and what's left to buy"))
		c.matsHead:Show()
		yy = yy + 18
	else
		c.matsHead:Hide()
	end
	local perRow = math.max(1, math.floor((w - 32 + 6) / (CHIP_W + 6)))
	for i, ch in ipairs(chips) do
		local chip = c.chips[i] or makeChip(c)
		c.chips[i] = chip
		local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
		chip:ClearAllPoints(); chip:SetPoint("TOPLEFT", 16 + col * (CHIP_W + 6), -(yy + row * (CHIP_H + 6)))
		if ch.mat then
			local m = ch.mat
			setIcon(chip.ic, m.id)
			chip.n:SetText(K.colored(m.have >= m.need and "success" or "text", m.have .. " / " .. m.need))
			chip.of:SetText(m.buy > 0 and ("buy " .. m.buy) or "enough")
			chip.gold:SetText(m.buy == 0 and "" or (m.gold and money(m.gold) or K.colored("warning", "no AH price")))
			chip.ic.tip = function(tt)
				tt:AddLine(" ")
				if m.id == BP.Tier1.ESSENCE then
					tt:AddLine("From disenchanting Hyjal Summit or Barrow Deeps loot, or the Auction House.", 1, 1, 1, true)
				end
				tt:AddLine(m.buy > 0 and ("Buy " .. m.buy .. (m.gold and (": " .. money(m.gold)) or ": search it once at the Auction House for a price")) or "You have enough.", 1, 1, 1, true)
			end
		else
			setIcon(chip.ic, ch.pattern.id)
			chip.n:SetText(K.colored(ch.have >= ch.n and "success" or "text", ch.have .. " / " .. ch.n))
			chip.of:SetText(ch.pattern.vendorName and ("from " .. ch.pattern.vendorName:match("^(%S+)")) or "patterns")
			chip.gold:SetText(ch.have >= ch.n and "" or (ch.gold > 0 and money(ch.gold) or K.colored("warning", "open vendor")))
			chip.ic.tip = function(tt)
				tt:AddLine(" ")
				tt:AddLine("Sold by " .. (ch.pattern.vendorName or "a vendor") .. ". " .. (ch.note or "Open the vendor's window once and BiS Path reads its price."), 1, 1, 1, true)
			end
		end
		chip:Show()
	end
	if #chips > 0 then yy = yy + math.ceil(#chips / perRow) * (CHIP_H + 6) + 6 end
	-- Each piece.
	c.piecesHead:ClearAllPoints(); c.piecesHead:SetPoint("TOPLEFT", 16, -yy)
	c.piecesHead:SetText("THE PIECES")
	yy = yy + 18
	for _, r in ipairs(c.pieces) do r:Hide() end
	for i, p in ipairs(plan.pieces) do
		local r = c.pieces[i] or makePiece(c)
		c.pieces[i] = r
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 16, -yy); r:SetPoint("RIGHT", c, "RIGHT", -16, 0)
		setIcon(r.ic, p.craft)
		r.name:SetText(BP.ItemName(p.craft))
		r.name:SetTextColor(K.itemColor(p.craft))
		local bits = {}
		for _, m in ipairs(p.reagents or {}) do bits[#bits + 1] = m.count .. " " .. (BP.ItemName(m.id) or m.name) end
		r.mats:SetText(p.have and "" or (#bits > 0 and table.concat(bits, ", ") or "reagents: hover its pattern in game once"))
		if p.have then r.state:SetText(K.colored("success", "yours"))
		else r.state:SetText(p.gold and p.gold > 0 and money(p.gold) or K.colored("warning", "not priced")) end
		r:Show()
		yy = yy + PIECE_H
	end
	yy = yy + 8
	c:SetHeight(yy)
	c:Show()
	return y + yy + 14
end

-- A key or attunement an instance needs (Forever.lua's F.KEYS): the key's
-- icon, who needs one, and whether you have it; open, why and the steps to
-- it (Polestar's chain progress), as a Tier 0.5 stage's.
function J.DrawLock(lock, y)
	local body = ui.rscroll.child
	local c = ui.lock
	if not c then
		c = CreateFrame("Frame", nil, body)
		c.card = c
		c.steps = {}
		c.bg = K.tex(c, "BACKGROUND", "panelAlt"); c.bg:SetAllPoints()
		c.edge = K.tex(c, "ARTWORK", "warning"); c.edge:SetWidth(2); c.edge:SetPoint("TOPLEFT"); c.edge:SetPoint("BOTTOMLEFT")
		c.key = CreateFrame("Button", nil, c); c.key:SetSize(32, 32); c.key:SetPoint("TOPLEFT", 14, -10)
		c.key.icon = c.key:CreateTexture(nil, "ARTWORK"); c.key.icon:SetPoint("TOPLEFT", 1, -1); c.key.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		c.key.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		c.key:SetScript("OnEnter", function(self)
			if not self.item then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(self.item); GameTooltip:Show()
		end)
		c.key:SetScript("OnLeave", function() GameTooltip:Hide() end)
		c.lockIcon = c:CreateTexture(nil, "OVERLAY"); c.lockIcon:SetSize(14, 14)
		c.lockIcon:SetPoint("BOTTOMRIGHT", c.key, "BOTTOMRIGHT", 5, -5)
		c.title = K.text(c, "label", "text"); c.title:SetPoint("TOPLEFT", c.key, "TOPRIGHT", 12, -1)
		c.sub = K.text(c, "small", "textMuted"); c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4)
		c.status = K.text(c, "small", "success", "RIGHT"); c.status:SetPoint("TOPRIGHT", -14, -18)
		c.toggle = K.pill(c, "Show the steps", function()
			state.openLock = state.openLock or {}
			state.openLock[c.lockKey] = not state.openLock[c.lockKey]
			J.Render(true)
		end)
		c.toggle:SetHeight(22); c.toggle:SetPoint("TOPRIGHT", -12, -15)
		c.why = K.text(c, "small", "textDim"); c.why:SetJustifyH("LEFT")
		c.alts = K.text(c, "small", "textMuted"); c.alts:SetPoint("TOPLEFT", c.sub, "BOTTOMLEFT", 0, -4)
		ui.lock = c
	end
	local w = math.max(300, (ui.rscroll:GetWidth() or 0) - 2 * INSET)
	c:ClearAllPoints(); c:SetPoint("TOPLEFT", INSET, -y); c:SetWidth(w)
	c.lockKey = lock.key
	local Sets = BP.Sets
	local have = Sets.HasKey(lock)
	local raid = lock.who == "each"
	c.key.item = lock.item
	c.key.icon:SetTexture(K.itemIcon(lock.item))
	local qr, qg, qb = K.itemColor(lock.item); BP.Border(c.key, qr, qg, qb, 0.85)
	c.lockIcon:SetTexture(K.MEDIA .. (have and "check" or "lock"))
	c.lockIcon:SetVertexColor(BP.Color(have and "success" or "warning"))
	c.edge:SetColorTexture(BP.Color(have and "success" or "warning"))
	c.title:SetText((raid and "Attunement: " or "Needs a key: ") .. lock.name)
	local bits = {}
	if lock.part then bits[#bits + 1] = "for " .. lock.part end
	bits[#bits + 1] = raid and "every raider needs their own" or "one per group is enough"
	if lock.sure == false then bits[#bits + 1] = K.colored("warning", "Classic needs it; not confirmed on Forever yet") end
	c.sub:SetText(table.concat(bits, "  ·  "))
	local ks = Sets.KeySteps(lock)
	local open = state.openLock and state.openLock[lock.key]
	if open == nil then open = not have and ks ~= nil end
	c.toggle:SetShown(not have and (ks ~= nil or lock.drop ~= nil))
	c.toggle.label:SetText(open and "Hide the steps" or (ks and ("Show the steps  " .. ks.done .. "/" .. ks.total) or "How to get it"))
	c.toggle:SetWidth(c.toggle.label:GetStringWidth() + 26)
	c.status:SetShown(have)
	c.status:SetText(have and (Sets.CanPick(lock) and not Sets.Have(lock.item) and "You can pick the lock" or "You have it") or "")
	c.title:SetPoint("RIGHT", c.toggle, "LEFT", -12, 0)
	c.sub:SetPoint("RIGHT", c, "RIGHT", -14, 0)
	for _, r in ipairs(c.steps) do r:Hide() end
	local h = 56
	-- Your other characters on this side: who has the key.
	local others = {}
	local myFaction = UnitFactionGroup and UnitFactionGroup("player")
	for _, ch in ipairs(BP.Alts and BP.Alts.Characters and BP.Alts.Characters() or {}) do
		if not ch.me and (not ch.faction or ch.faction == myFaction) and #others < 8 then
			others[#others + 1] = (ch.keys[lock.key] and (BP.InlineIcon("check", 10, "success") .. " " .. K.colored("text", ch.name))
				or K.colored("textMuted", ch.name .. " —"))
		end
	end
	c.alts:SetShown(#others > 0)
	if #others > 0 then
		c.alts:SetText("Your characters:  " .. table.concat(others, "    "))
		h = h + 16
	end
	if open and not have then
		local lines = {}
		if lock.why then lines[#lines + 1] = lock.why end
		if lock.drop then lines[#lines + 1] = K.colored("text", lock.drop) end
		if lock.note then lines[#lines + 1] = lock.note end
		c.why:ClearAllPoints(); c.why:SetPoint("TOPLEFT", 14, -h); c.why:SetPoint("RIGHT", c, "RIGHT", -14, 0)
		c.why:SetText(table.concat(lines, "\n"))
		c.why:Show()
		h = h + (c.why:GetStringHeight() or 14) + 10
		local nextSet = false
		for i, step in ipairs(ks and ks.steps or {}) do
			local r = stepRow(c, i)
			local isNext = not nextSet and step.state ~= "done"
			if isNext then nextSet = true end
			fillStep(r, step, isNext, i == #ks.steps)
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 14, -h); r:SetPoint("RIGHT", c, "RIGHT", -12, 0)
			h = h + r:GetHeight()
		end
		h = h + 8
	else
		c.why:Hide()
	end
	c:SetHeight(h)
	c:Show()
	return y + h + 14
end

-- Draws the path at y; returns the new y.
function J.DrawPath(path, y)
	local body = ui.rscroll.child
	local p = ui.pathIntro
	if not p then
		p = CreateFrame("Frame", nil, body)
		p.count = K.text(p, "small", "textMuted", "RIGHT")
		p.count:SetPoint("TOPRIGHT", 0, 0)
		p.note = K.text(p, "small", "textMuted", "CENTER")
		p.segs = {}
		makeFlow(p)
		ui.pathIntro = p
		ui.stages = pool(body, makeStage)
	end
	local w = math.max(300, (ui.rscroll:GetWidth() or 0) - 2 * INSET)
	p:ClearAllPoints(); p:SetPoint("TOPLEFT", INSET, -y); p:SetWidth(w)
	-- The flow, with the first stage's own pieces as the example.
	local first = path.stages[1]
	local ex = { first and first.from[1], nil, first and first.to[1] }
	local labels = { "Your Dungeon Set piece", "The Tier 0.5 chain", "Its Tier 0.5 upgrade" }
	local span = 3 * 150 + 2 * 40
	local fx = math.floor((w - span) / 2)
	for i, n in ipairs(p.flow) do
		n:ClearAllPoints(); n:SetPoint("TOPLEFT", fx + (i - 1) * 190, 0)
		if ex[i] then
			n.icon:SetTexture(K.itemIcon(ex[i])); n.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
			local qr, qg, qb = K.itemColor(ex[i]); BP.Border(n.frame, qr, qg, qb, 0.85)
		else
			n.icon:SetTexture(K.MEDIA .. "icon-note"); n.icon:SetTexCoord(0, 1, 0, 1)
			n.icon:SetVertexColor(BP.Color("accent")); BP.Border(n.frame, 1, 1, 1, 0.12)
		end
		n.label:SetText(labels[i])
		if n.arrow then n.arrow:ClearAllPoints(); n.arrow:SetPoint("CENTER", p, "TOPLEFT", fx + (i - 1) * 190 + 170, -16) end
	end
	p.note:ClearAllPoints(); p.note:SetPoint("TOP", 0, -64); p.note:SetWidth(w)
	p.note:SetText("A long chain: four stages over days of play (dungeon runs, summons, gold and hand-ins), from level 58. The pieces you hand in are used up.")
	-- The progress strip: a segment a stage; what's left to pay at its right.
	local n = #path.stages
	local segW = (w - (n - 1) * 4) / n
	local gold = 0
	for i, st in ipairs(path.stages) do
		gold = gold + (st.gold or 0)
		local seg = p.segs[i]
		if not seg then seg = p:CreateTexture(nil, "ARTWORK"); p.segs[i] = seg end
		seg:ClearAllPoints(); seg:SetSize(segW, 4)
		seg:SetPoint("TOPLEFT", (i - 1) * (segW + 4), -104)
		local col = st.state == "done" and "success" or st.state == "now" and "accent" or "text"
		local r, g, b = BP.Color(col)
		seg:SetColorTexture(r, g, b, st.state == "later" and 0.12 or 0.9)
		seg:Show()
	end
	for i = n + 1, #p.segs do p.segs[i]:Hide() end
	-- Your characters of the set's class: how far each is.
	if not p.alts then p.alts = K.text(p, "small", "textMuted") end
	p.alts:ClearAllPoints(); p.alts:SetPoint("TOPLEFT", 0, -86)
	local mask
	local C = Polestar and Polestar.Codex
	local okQ, rec = pcall(function() return first and C and C.Quest(first.quest) end)
	mask = okQ and rec and rec.classes or nil
	local bits = {}
	for _, ch in ipairs(BP.Alts and BP.Alts.Characters and BP.Alts.Characters() or {}) do
		if mask and BP.ClassAllowed(mask, ch.class) and (not path.lookup or not ch.me) and #bits < 5 then
			local d = 0
			for _, st in ipairs(path.stages) do if ch.t05[st.quest] then d = d + 1 end end
			bits[#bits + 1] = K.colored("text", ch.name) .. " " .. K.colored(d == #path.stages and "success" or "textMuted", d .. "/" .. #path.stages)
		end
	end
	p.alts:SetText(#bits > 0 and ((path.lookup and "Your characters of this class:  " or "Your characters:  ") .. table.concat(bits, "    ")) or "")
	p.count:ClearAllPoints(); p.count:SetPoint("TOPRIGHT", 0, -86)
	p.count:SetText((path.lookup and (n .. " stages") or (path.done .. " of " .. n .. " stages done"))
		.. (gold > 0 and ("    |T" .. GOLD_ICON .. ":12:12|t " .. math.floor(gold / 10000) .. (path.lookup and " in all" or " to go")) or ""))
	local ph = 112
	p:SetHeight(ph); p:Show()
	y = y + ph + 14
	state.openStage = state.openStage or {}
	for si, st in ipairs(path.stages) do
		local c = ui.stages:Next()
		c:ClearAllPoints(); c:SetPoint("TOPLEFT", INSET, -y); c:SetPoint("RIGHT", body, "RIGHT", -INSET, 0)
		local stat = STATUS[st.state] or STATUS.later
		-- The disc: done a tick, else the number; the next one in the accent.
		local dr, dg, db = BP.Color(st.state == "done" and "success" or st.state == "now" and "accent" or "panelAlt")
		c.disc:SetVertexColor(dr, dg, db, st.state == "later" and 1 or 0.9)
		c.num:SetText(st.n <= 4 and tostring(st.n) or "?")
		c.num:SetShown(st.state ~= "done")
		c.num:SetTextColor(BP.Color(st.state == "now" and "bg" or "textDim"))
		c.numTick:SetShown(st.state == "done")
		c.numTick:SetVertexColor(BP.Color("bg"))
		c.line:SetShown(si < #path.stages)
		c.title:SetText(st.title)
		c.where:SetText(table.concat({ st.npc or "", st.zone or "" }, "  ·  "):gsub("^[%s·]+", ""):gsub("[%s·]+$", ""))
		c.chips:SetText(chipText(st))
		local sr, sg, sb = BP.Color(stat[2])
		c.status.bg:SetColorTexture(sr, sg, sb, 0.16)
		c.status.label:SetText(stat[1]); c.status.label:SetTextColor(sr, sg, sb)
		c.status:SetWidth(c.status.label:GetStringWidth() + 16)
		c.edge:SetShown(st.state == "now")
		c.guide.quest = st.quest
		c.guide:SetShown(st.state ~= "done")
		c.card:SetAlpha((st.state == "later" and not path.lookup) and 0.85 or 1)
		c.status:SetShown(not path.lookup)
		-- X turns into Y: a row a slot, its Dungeon Set 1 piece -> its Tier 0.5 piece.
		local fromOf = {}
		for _, id in ipairs(st.from) do
			local it = Polestar and Polestar.ItemDB and Polestar.ItemDB.Get and Polestar.ItemDB.Get(id)
			local g = it and BP.INV_GROUP[it.inv]
			if g then fromOf[g] = id end
		end
		local py = 52
		for _, r in ipairs(c.pairs) do r:Hide() end
		for i, to in ipairs(st.to) do
			local it = Polestar and Polestar.ItemDB and Polestar.ItemDB.Get and Polestar.ItemDB.Get(to)
			local g = it and BP.INV_GROUP[it.inv]
			local from = g and fromOf[g]
			local r = pairRow(c, i)
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 14, -py); r:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
			if from then
				local have = not path.lookup and Sets_Have and Sets_Have(from)
				fillSide(r.from, from, have and "Dungeon Set 1  ·  yours" or "Dungeon Set 1", have)
			else
				r.from:Hide()
			end
			local got = not path.lookup and Sets_Have and Sets_Have(to)
			fillSide(r.to, to, (BP.GROUP_LABEL and BP.GROUP_LABEL[g] or g or "") .. (got and "  ·  yours" or ""), got)
			r.arrow:SetShown(from ~= nil)
			r:Show()
			py = py + PAIR_H
		end
		-- The steps: open on the stage you're on, folded on the others
		-- (a row opens them); a done stage keeps only its pieces.
		for _, r in ipairs(c.steps) do r:Hide() end
		c.fold:Hide()
		local open = state.openStage[st.quest]
		if open == nil then open = st.state == "now" or (path.lookup and si == 1) end
		local steps = st.steps or {}
		local ly = py + 6
		if st.state ~= "done" and #steps > 0 then
			c.rule:ClearAllPoints(); c.rule:SetPoint("TOPLEFT", 14, -(py + 2)); c.rule:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
			c.rule:Show()
			c.fold.quest, c.fold.open = st.quest, open
			c.fold:ClearAllPoints(); c.fold:SetPoint("TOPLEFT", 14, -ly); c.fold:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
			c.fold.chev:SetTexture(K.MEDIA .. (open and "chevron-down" or "chevron-right"))
			local left = 0
			for _, step in ipairs(steps) do if step.state ~= "done" then left = left + 1 end end
			c.fold.label:SetText(open and "Hide the steps" or ("Show the " .. left .. (left == 1 and " step" or " steps")))
			c.fold:Show()
			ly = ly + 28
			if open then
				local nextDone = false
				for i, step in ipairs(steps) do
					local r = stepRow(c, i)
					local isNext = not nextDone and step.state ~= "done" and st.state == "now"
					if step.state ~= "done" then nextDone = true end
					r:ClearAllPoints(); r:SetPoint("TOPLEFT", 14, -ly); r:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
					fillStep(r, step, isNext, i == #steps)
					ly = ly + r:GetHeight()
				end
			end
		else
			c.rule:Hide()
		end
		local h = ly + 10
		c:SetHeight(h)
		y = y + h + 12
	end
	return y + 4
end

-- Sets: your dungeon and raid sets on the left (the search well filters
-- them by set or piece), the chosen one's pieces on the right: where each
-- drops, how often, have or pinned, and opened, Pin to its slot.
local function renderSets(keepScroll)
	local Sets = BP.Sets
	local body = ui.rscroll.child
	ui.places:Reset(); ui.groups:Reset(); ui.heads:Reset(); ui.drops:Reset(); ui.wings:Reset(); ui.empty:Hide()
	ui.shownSet = nil
	ui.pinAll:Hide()
	if ui.pathIntro then ui.pathIntro:Hide(); ui.stages:Reset() end
	if ui.upLink then ui.upLink:Hide() end
	if ui.craft then ui.craft:Hide() end
	if not (Sets and Sets.Ready()) then
		ui.title:SetText("Sets")
		ui.sub:SetText("")
		ui.empty:SetText("Reading the dungeon and raid loot for sets…"); ui.empty:Show()
		body:SetHeight(80); ui.lscroll.child:SetHeight(1)
		if Sets then Sets.Build(function() J.Render() end) end
		return
	end
	local q = state.query and state.query:lower()
	local list = {}
	for _, set in ipairs(Sets.List(state.setsClass)) do
		local hit = not q or set.name:lower():find(q, 1, true)
		if not hit then
			for _, id in ipairs(set.items) do if itemName(id):lower():find(q, 1, true) then hit = true; break end end
		end
		if hit then list[#list + 1] = set end
	end
	local sel
	for _, set in ipairs(list) do if set.id == state.set then sel = set end end
	sel = sel or list[1]
	state.set = sel and sel.id or nil
	-- The list, under Dungeon sets / Raid sets.
	local y, lastKind = 4, nil
	local lbody = ui.lscroll.child
	for _, set in ipairs(list) do
		local kindKey = set.t05 and "t05" or set.kind
		if kindKey ~= lastKind then
			local g = ui.groups:Next()
			g:SetText(set.t05 and "Tier 0.5: quest chain" or set.kind == "raid" and "Raid sets" or "Dungeon sets")
			g:ClearAllPoints(); g:SetPoint("TOPLEFT", INSET, -y - 6)
			y = y + 26
			lastKind = kindKey
		end
		local r = ui.places:Next()
		r.key = set.id
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", lbody, "RIGHT", 0, 0)
		local on = sel and set.id == sel.id
		r.sel:SetShown(on); r.bar:SetShown(on)
		r.name:SetText(set.name)
		r.name:SetTextColor(BP.Color(on and "text" or (set.mine and "textDim" or "textMuted")))
		r.range:SetText(set.have .. "/" .. #set.items)
		y = y + 28
	end
	-- Whose sets: yours (the default: a short list), one class's, or every class's.
	if not ui.whoseSets then
		local b = CreateFrame("Button", nil, lbody)
		b:SetHeight(26)
		b.label = K.text(b, "small", "accent"); b.label:SetPoint("LEFT", INSET, 0)
		b:SetScript("OnClick", function(self)
			-- Whose sets: yours, every class's, or one class's (yours and
			-- your characters' classes first).
			local items = { { text = "Your sets", func = function() state.setsClass = nil; J.Render() end } }
			local seen = { [select(2, UnitClass("player"))] = true }
			for _, ch in ipairs(BP.Alts and BP.Alts.Characters and BP.Alts.Characters() or {}) do
				if not seen[ch.class] then
					seen[ch.class] = true
					local cls = ch.class
					items[#items + 1] = { text = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls) .. "  (" .. ch.name .. ")",
						func = function() state.setsClass = cls; J.Render() end }
				end
			end
			for _, cls in ipairs(BP.CLASSES) do
				if not seen[cls] then
					items[#items + 1] = { text = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls,
						func = function() state.setsClass = cls; J.Render() end }
				end
			end
			items[#items + 1] = { text = "Every class", func = function() state.setsClass = true; J.Render() end }
			if BP.ShowMenu then BP.ShowMenu(self, items) end
		end)
		b:SetScript("OnEnter", function(self) self.label:SetTextColor(BP.Color("text")) end)
		b:SetScript("OnLeave", function(self) self.label:SetTextColor(BP.Color("accent")) end)
		ui.whoseSets = b
	end
	ui.whoseSets:ClearAllPoints(); ui.whoseSets:SetPoint("TOPLEFT", 0, -(y + 6)); ui.whoseSets:SetPoint("RIGHT", lbody, "RIGHT", 0, 0)
	local whose = state.setsClass == true and "Every class's sets"
		or type(state.setsClass) == "string" and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[state.setsClass] or state.setsClass) .. " sets")
		or "Your sets"
	ui.whoseSets.label:SetText(whose .. "  " .. BP.InlineIcon("chevron-down", 9, "accent") .. K.colored("textMuted", "  other classes"))
	ui.whoseSets:Show()
	y = y + 34
	lbody:SetHeight(math.max(1, y + 8))
	ui.lscroll:UpdateThumb()
	y = 8
	if not sel then
		ui.title:SetText("Sets")
		ui.sub:SetText("")
		ui.empty:SetText(q and "No set or piece matches."
			or (state.setsClass and "No dungeon or raid set for them drops in Polestar's loot lists.")
			or "No dungeon or raid set you wear drops in Polestar's loot lists.")
		ui.empty:Show(); y = 80
	else
		ui.shownSet = sel
		ui.pinAll:SetShown(sel.mine ~= false)
		ui.title:SetText(sel.name)
		local isChain = false
		for _, src in pairs(sel.src) do if src.quest then isChain = true end end
		local lv = isChain and "from level 58" or ((sel.req == sel.hi) and ("level " .. sel.req) or ("levels " .. sel.req .. "–" .. sel.hi))
		ui.sub:SetText((isChain and "Tier 0.5 set" or sel.kind == "raid" and "Raid set" or "Dungeon set") .. "  ·  " .. lv
			.. (sel.mine == false and ("  ·  " .. BP.UIKit.colored("warning", "another class's: looked up, without your progress"))
				or ("  ·  " .. sel.have .. " of " .. #sel.items .. " yours"))
			.. (sel.pinned > 0 and ("  ·  " .. BP.UIKit.colored("accent", sel.pinned .. " pinned")) or ""))
		-- A Tier 0.5 set: how it's made first, stage by stage.
		local path = Sets.Path and Sets.Path(sel, sel.mine == false)
		ui.pinAll.label:SetText(path and "Plan the upgrade" or "Pin missing pieces")
		ui.pinAll:SetWidth(ui.pinAll.label:GetStringWidth() + 32)
		-- Its stages carry their own headings: the drop columns go.
		ui.cols:SetShown(not path)
		if path then y = J.DrawPath(path, y)
		else
			-- A Dungeon Set 1: what it turns into, one click from its guide.
			local up = Sets.UpgradeOf and Sets.UpgradeOf(sel)
			if up then y = J.DrawUpgradeLink(sel, up, y) end
			-- Forever's Tier 1: what crafting its pieces takes and costs.
			local craft = sel.kind == "raid" and BP.Tier1 and BP.Tier1.Plan(sel)
			if craft then y = J.DrawCraftPlan(craft, y) end
		end
		local h = ui.heads:Next()
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", body, "RIGHT", 0, 0)
		h.glyph:SetTexture(K.MEDIA .. (sel.kind == "raid" and "icon-elite" or "icon-dungeon"))
		h.glyph:SetVertexColor(BP.Color("textDim"))
		h.label:SetText(table.concat(sel.places, ", "))
		h.label:SetTextColor(BP.Color("place"))
		h.count:SetText(#sel.items .. " pieces")
		h.count:SetTextColor(BP.Color("textMuted"))
		y = y + HEAD_H + 2
		for _, id in ipairs(sel.items) do
			local src = sel.src[id]
			local d = J.Drop(id, src.from.npc)
			local r = ui.drops:Next()
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
			fillDrop(r, d, src.from)
			r.sub:SetText((d.slot or "") .. "  ·  " .. (src.quest and ("Quest: " .. src.from.name)
				or (src.inst.name .. "  ·  " .. (src.trash and (src.from.name .. " (trash)") or src.from.name))))
			if Sets.Have(id) then
				r.fit:SetText("yours"); r.fit:SetTextColor(BP.Color("success"))
			elseif Sets.Pinned(id) then
				r.fit:SetText("pinned"); r.fit:SetTextColor(BP.Color("accent"))
			end
			y = y + DROP_H
			if state.open == d.id .. ":" .. tostring(src.from.npc) then y = J.Details(d, src.from, y) end
		end
	end
	body:SetHeight(math.max(1, y))
	if not keepScroll then ui.rscroll:SetVerticalScroll(0) end
	ui.rscroll:UpdateThumb()
end

function J.Render(keepScroll)
	if ui and ui.cols then ui.cols:Show() end
	if not (page and page:IsShown()) then return end
	if ui.detail then ui.detail:Hide() end
	if ui.lock then ui.lock:Hide() end
	if ui.whoseSets then ui.whoseSets:Hide() end
	if state.kind ~= "sets" and state.kind ~= "raids" then state.kind = "plan" end
	for _, b in ipairs(ui.kinds) do b:SetOn(b.key == state.kind); b:Hide() end
	ui.flbis:SetShown(state.kind ~= "sets")
	for _, b in ipairs(ui.shows) do b:SetOn(b.key == J.Show()); b:SetShown(state.kind ~= "sets") end
	if state.kind == "sets" then
		ui.search.hint:SetText("Sets and pieces")
		return renderSets(keepScroll)
	end
	ui.search.hint:SetText("Items, bosses, places")
	ui.pinAll:Hide()
	-- The Sets view's path (its intro, stages and upgrade link) off this view.
	if ui.pathIntro then ui.pathIntro:Hide(); ui.stages:Reset() end
	if ui.upLink then ui.upLink:Hide() end
	if ui.craft then ui.craft:Hide() end
	local raids = state.kind == "raids"
	local list = raids and J.RaidList() or J.PlanInstances()
	local sel = chosen(list)
	drawList(list, state.query and nil or sel)
	ui.heads:Reset(); ui.drops:Reset(); ui.wings:Reset(); ui.empty:Hide()
	local body = ui.rscroll.child
	local y = 8
	if state.query then
		if not J.TrashReady() then J.BuildTrash(function() J.Render() end) end
		local hits = J.Search(state.query, state.searchAll)
		ui.title:SetText('"' .. state.query .. '"')
		ui.sub:SetText(#hits == 0 and "No drops match in your runs. Every dungeon's loot is in Forever Leveling BiS." or (#hits .. (#hits >= MAX_HITS and "+ drops" or (#hits == 1 and " drop" or " drops"))
			.. (state.show == "plan" and " for your plan, across " or " for your plan or upgrades, across ") .. (state.searchAll and "every dungeon and raid" or "your runs")))
		-- Hits grouped under "Place · Boss".
		local i = 1
		while i <= #hits do
			local hit = hits[i]
			local boss = { name = hit.boss.name, npc = hit.boss.npc, items = {} }
			boss.trash, boss.npcOf, boss.mobOf = hit.boss.trash, hit.boss.npcOf, hit.boss.mobOf
			while i <= #hits and hits[i].boss == hit.boss do boss.items[#boss.items + 1] = hits[i].d.id; i = i + 1 end
			y = drawBoss(boss, (hit.inst.name or hit.inst.rec.name) .. "  ·  " .. hit.boss.name, y, hit.inst.rec.key)
		end
	elseif sel then
		local total, shown = 0, 0
		-- The key card: a part shows it only when its bosses are behind the door.
		local lock = BP.Sets and BP.Sets.Lock(sel.rec.key)
		if lock and sel.part and (lock.bosses or lock.wings) then
			local behind = false
			for _, b in ipairs(sel.part.bosses) do if b.npc and BP.Sets.Lock(sel.rec.key, b.npc) then behind = true end end
			if not behind then lock = nil end
		end
		if lock then y = J.DrawLock(lock, y) end
		-- A part: just its bosses, no wing headings (its name says which).
		local wings = not sel.part and J.Wings(sel.rec)
		if wings then
			-- In wings (Stratholme's two sides): each wing's heading, then its bosses.
			for _, g in ipairs(wings) do
				local h = ui.wings:Next()
				h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", ui.rscroll.child, "RIGHT", 0, 0)
				h.label:SetText(g.wing and g.wing[2] or "Elsewhere")
				h.sub:SetText(g.wing and g.wing[3] or "")
				h:Show()
				local top = y
				y = y + WING_H
				local ups, n = 0, 0
				for _, b in ipairs(g.bosses) do
					local u, k
					y, u, k = drawBoss(b, b.name, y, sel.rec.key)
					ups, n = ups + u, n + k
				end
				total, shown = total + ups, shown + n
				h.count:SetText(ups > 0 and (ups .. (ups == 1 and " upgrade" or " upgrades")) or "")
				-- Nothing for you in the wing: the heading goes too.
				if n == 0 then h:Hide(); y = top end
			end
		else
			for _, b in ipairs(sel.part and sel.part.bosses or sel.rec.bosses or {}) do
				local u, k
				y, u, k = drawBoss(b, b.name, y, sel.rec.key)
				total, shown = total + u, shown + k
			end
		end
		-- Then the trash, once the mobs are read (the first time, a moment).
		if J.TrashReady() then
			local t = J.Trash(sel.rec)
			if t then
				local u, k
				y, u, k = drawBoss(t, sel.part and ("Trash, anywhere in " .. sel.rec.name) or "Trash", y, sel.rec.key)
				total, shown = total + u, shown + k
			end
		else
			J.BuildTrash(function() J.Render() end)
		end
		ui.title:SetText(sel.name or sel.rec.name)
		ui.sub:SetText(J.Range(sel) .. ((sel.lo and sel.hi) and " levels" or "")
			.. ((sel.entry and sel.entry < (sel.lo or 0)) and ("  ·  enter from " .. sel.entry) or "")
			.. ((sel.part and sel.part.wing[3]) and ("  ·  " .. sel.part.wing[3]) or "")
			.. "  ·  " .. #(sel.part and sel.part.bosses or sel.rec.bosses or {}) .. " bosses"
			.. ((sel.picks or 0) > 0 and ("  ·  " .. BP.UIKit.colored("accent", sel.picks .. (sel.picks == 1 and " pick" or " picks") .. " in your plan")) or "")
			.. (total > 0 and ("  ·  " .. BP.UIKit.colored("success", total .. (total == 1 and " upgrade" or " upgrades") .. " for you")) or ""))
		if shown == 0 and #(sel.rec.bosses or {}) > 0 then
			ui.empty:SetText("Nothing that drops in " .. (sel.name or sel.rec.name) .. (state.show == "plan" and " is on your plan. All upgrades shows the rest." or " is on your plan or an upgrade for you.")
				.. " Every drop is in Forever Leveling BiS's Dungeon loot."); ui.empty:Show(); y = lock and y or 80
		end
		if #(sel.rec.bosses or {}) == 0 then
			ui.empty:SetText("Polestar has no loot list for " .. sel.rec.name .. "."); ui.empty:Show(); y = 80
		end
	elseif raids then
		ui.title:SetText("Raids")
		ui.sub:SetText("")
		ui.empty:SetText((BP.RaidLoot and not BP.RaidLoot.Done()) and "Asking Forever Leveling BiS about Forever's raid loot… a moment."
			or "No raids to show: Polestar knows none, and Forever Leveling BiS isn't answering (is it loaded?).")
		ui.empty:Show(); y = 80
	else
		ui.title:SetText("Your runs")
		ui.sub:SetText("")
		ui.empty:SetText(not codex() and "Polestar's Codex isn't loaded: its dungeons and their drops come from it."
			or not BP.LastPlan and "Optimize in the Plan tab: this tab lists the dungeons and raids your plan runs, with what each drops for you. Every dungeon's loot is in Forever Leveling BiS."
			or "Your plan doesn't run any dungeon or raid. Every dungeon's loot is in Forever Leveling BiS.")
		ui.empty:Show(); y = 80
	end
	body:SetHeight(math.max(1, y))
	if not keepScroll then ui.rscroll:SetVerticalScroll(0) end
	ui.rscroll:UpdateThumb()
end
