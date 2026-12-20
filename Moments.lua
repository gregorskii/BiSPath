-- BiS Path in the moment: the times in play when an upgrade is right there.
--
--   Dungeons   on the way in, what drops here that is an upgrade for you (and
--              which picks of your plan), boss by boss; the tracker lists them.
--   Rolls      on a Need/Greed roll, a line over the roll: an upgrade (and how
--              much), or one of your plan's picks.
--   Keep       a pick in your bags (waiting for its level, or not yet worn) or
--              a reagent a craft pick needs: its tooltip says so; at a vendor
--              you are told before you sell it, and asked to buy it back after.
--   Drift      equip something better (a lucky drop): picks it made pointless
--              leave the plan, and you are told which.
--   Progress   on a new level: how much better your gear is than at the last.
--
-- Only words on screen: nothing is rolled, kept, bought or sold for you,
-- except a buyback you confirm.
local _, ns = ...
local BP = ns.BP

local M = {}
BP.Moments = M

local function codex() return Polestar and Polestar.Codex end
local function itemName(id) return BP.ItemName(id) end
local function itemLink(id) return BP.ItemLink(id) end
local function idOf(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end
local function level() return UnitLevel("player") or 1 end

local LABEL = {
	head = "Head", neck = "Neck", shoulder = "Shoulder", back = "Back", chest = "Chest", wrist = "Wrist",
	hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket",
	w2h = "Two-hand", w1h = "One-hand", wmh = "Main hand", woh = "Off hand", shield = "Shield",
	held = "Off hand", ranged = "Ranged",
}

-- The plan's picks still to get: itemId -> entry.
local function planPicks()
	local out = {}
	for _, e in ipairs(BP.LastPlan and BP.LastPlan.slots or {}) do
		if e.pick and not e.have and not e.small then out[e.pick.id] = e end
	end
	return out
end
M.PlanPicks = planPicks

-- Where an item stands for its slot: 1, the slot's best by your spec's
-- score (BiS); 2, the second best; nil otherwise (the plan's `top`, as BiS
-- lists count: raids and PvP only when the plan has them on). Second
-- result: true when it is your plan's pick (one you already have doesn't
-- count). A plan saved before slots kept `top`: its pick is 1, the first
-- runner-up 2.
local rankCache = setmetatable({}, { __mode = "k" })
function M.PlanRank(id)
	local plan = BP.LastPlan
	if not plan then return nil, false end
	local c = rankCache[plan]
	if not c then
		c = { rank = {}, pick = {} }
		for _, e in ipairs(plan.slots or {}) do
			if e.pick and not e.have then c.pick[e.pick.id] = true end
			if type(e.top) == "table" then
				for i, tid in ipairs(e.top) do
					if not c.rank[tid] or i < c.rank[tid] then c.rank[tid] = i end
				end
			elseif e.pick then
				if not e.have then c.rank[e.pick.id] = 1 end
				local alt = e.alts and e.alts[1]
				if alt and alt.id and not c.rank[alt.id] then c.rank[alt.id] = 2 end
			end
		end
		rankCache[plan] = c
	end
	return c.rank[id], c.pick[id] or false
end

-- Your plan already goes for something better in this item's slot: the
-- weakest of those picks (a ring or trinket: both slots' picks beat it), or
-- nil. A +64% ring that is 27th for the slot, under your plan's Fordring's
-- Seal, is no reason to farm. Plans for one spec only (a hybrid's scores are
-- shares, not points).
-- An item a pick's quest asks for (the Devout Skirt, for Anthion's Parting
-- Words and its Virtuous Skirt): that pick's id, else nil. Cached per plan.
-- One quest can take two picks' pieces (Saving the Best for Last: the Devout
-- Crown and Robe): each goes to the pick for its own slot.
local neededCache = setmetatable({}, { __mode = "k" })
local function slotGroup(id)
	local IDB = Polestar and Polestar.ItemDB
	local it = id and IDB and IDB.Get and IDB.Get(id)
	return it and BP.INV_GROUP[it.inv] or nil
end
local function neededMaps()
	local plan = BP.LastPlan
	if not plan then return nil end
	local c = neededCache[plan]
	if not c then
		-- need: item -> pick; base: pick -> { base = the piece for its slot, asks = every gear piece the quest takes }
		c = { need = {}, base = {} }
		local C = codex()
		for _, e in ipairs(plan.slots or {}) do
			local row = e.pick and not e.have and e.src and e.src.row
			local qid = row and row.type == "quest" and row.src and row.src.quest
			local q = qid and C and C.Quest and C.Quest(qid)
			local pg = q and slotGroup(e.pick.id)
			local b = { asks = {} }
			for _, o in ipairs(q and q.objectives or {}) do
				if o.type == "item" and o.id then
					local g = slotGroup(o.id)
					local mine = g ~= nil and g == pg
					if not c.need[o.id] or mine then c.need[o.id] = e.pick.id end
					if g then b.asks[#b.asks + 1] = o.id end
					if mine and not b.base then b.base = o.id end
				end
			end
			if b.base then c.base[e.pick.id] = b end
		end
		neededCache[plan] = c
	end
	return c
end
function M.NeededFor(id)
	local c = neededMaps()
	return c and c.need[id] or nil
end

-- The piece you already have for a pick (the Devout Crown in your bags, for
-- the Virtuous Crown): no drop left to farm, only its quest. -> base id, and
-- the quest's other pieces you don't have yet (the Devout Robe goes in with
-- the Crown), else nil.
function M.BaseInHand(pickId)
	local c = neededMaps()
	local b = c and pickId and c.base[pickId]
	local S = BP.Sets
	if not (b and S and S.Have and S.Have(b.base)) then return nil end
	local missing = {}
	for _, id in ipairs(b.asks) do
		if id ~= b.base and not S.Have(id) then missing[#missing + 1] = id end
	end
	return b.base, missing
end

-- Which of those pieces you hold, as a string: caches keyed on it notice a loot.
function M.HeldSig()
	local c = neededMaps()
	local S = BP.Sets
	if not (c and S and S.Have) then return "" end
	local ids = {}
	for id in pairs(c.need) do if S.Have(id) then ids[#ids + 1] = id end end
	table.sort(ids)
	return table.concat(ids, ",")
end

-- A piece a pick's quest takes that you don't have yet: that pick's id, else
-- nil. (Once it's in your bags, no run is for it.)
function M.StillNeeded(id)
	local pick = M.NeededFor(id)
	local S = BP.Sets
	if pick and S and S.Have and S.Have(id) then return nil end
	return pick
end

local MAINS, OFFS = { w2h = true, w1h = true, wmh = true }, { woh = true, shield = true, held = true }
function M.BelowPlan(id)
	local plan = BP.LastPlan
	if not plan or (plan.lines and #plan.lines > 1) then return nil end
	if M.NeededFor(id) then return nil end -- a pick's quest asks for it
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(id)
	local g = it and BP.INV_GROUP[it.inv]
	local mine = g and BP.SpecScore and BP.SpecScore(id)
	if not mine then return nil end
	local weakest
	for _, e in ipairs(plan.slots or {}) do
		local key = e.slot and e.slot.key
		local sg = e.slot and (e.slot.group or e.slot.key)
		if sg == g or (key == "mainhand" and MAINS[g]) or (key == "offhand" and OFFS[g]) then
			local p = e.pick
			if not (p and not e.have and p.id ~= id and (p.score or 0) > mine + 0.5) then return nil end
			if not weakest or p.score < weakest.score then weakest = p end
		end
	end
	return weakest and weakest.id or nil
end

-- What an item would be for you, now or (within `ahead` levels) when you can
-- wear it: { item, points, pct, slot, atLevel, lasts } when it is worth it
-- (your Upgrade at least setting), else nil. Gear your class can't wear: nil.
function M.Judge(id, ahead)
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(id)
	local group = it and BP.INV_GROUP[it.inv]
	if not group then return nil end
	local lv = level()
	local req = it.req or 0
	if req > lv + (ahead or 0) then return nil end
	local _, classFile = UnitClass("player")
	if not BP.Usable(it, classFile, math.max(lv, req)) then return nil end
	local later = req > lv
	local points, pct = BP.UpgradeOf(id, later)
	if not (BP.WorthIt and BP.WorthIt(points, pct)) then return nil end
	local r = { item = id, points = points, pct = pct, slot = LABEL[group] or group, atLevel = later and req or nil }
	local to = BP.LastsTo and BP.LastsTo(id)
	if to and to - math.max(lv, req) >= 5 then r.lasts = to end
	return r
end

---------------------------------------------------------------------------
-- Dungeons
---------------------------------------------------------------------------

-- The instance you are in, as the Codex has it (its bosses and their loot),
-- or nil outside one.
local byMap = {}
function M.Instance()
	local K = Polestar and Polestar.Compat
	local map = K and K.GetInstanceMapID and K.GetInstanceMapID()
	local C = codex()
	if not (map and C and C.Each and C.Instance) then return nil end
	if byMap[map] == nil then
		byMap[map] = false
		C.Each("instance", function(key)
			local rec = C.Instance(key)
			if rec and rec.map == map then byMap[map] = key; return false end
		end)
	end
	return byMap[map] and C.Instance(byMap[map]) or nil
end

-- Which part you're in, in a place in parts (Blackrock Spire's Lower and
-- Upper, Stratholme's sides, Dire Maul's and Scarlet Monastery's wings):
-- { order, name, how } as J.WingOf has it, or nil when it can't tell. The
-- game names neither, so, in this order: the floor you stand on when a
-- part's boss died there before (remembered for good; a floor two parts
-- share is no answer), the area you stand in (Forever.lua's PART_AREAS, not
-- yet checked on Forever, so what was seen comes first), and the last boss
-- down this visit.
local lastPart -- { key, order }: the part of the last boss down
local function playerMap()
	if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
	local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
	return ok and BP.Known(m) or nil
end
local function partFloors(key)
	local db = BP.Account()
	db.partFloors = db.partFloors or {}
	db.partFloors[key] = db.partFloors[key] or {}
	return db.partFloors[key]
end
function M.PartHere(inst)
	inst = inst or M.Instance()
	local J, F = BP.Journal, BP.Forever
	local wings = inst and J and J.Wings and J.Wings(inst)
	if not wings then return nil end
	local function wing(order)
		for _, g in ipairs(wings) do if g.wing and g.wing[1] == order then return g.wing end end
	end
	local map = playerMap()
	local o = map and partFloors(inst.key)[map]
	if o and wing(o) then return wing(o) end
	local areas = F and F.PART_AREAS
	if areas then
		for _, fn in ipairs({ GetSubZoneText, GetMinimapZoneText }) do
			local ok, s = pcall(fn)
			s = ok and BP.Known(s)
			local name = type(s) == "string" and areas[s]
			for _, g in ipairs(name and wings or {}) do
				if g.wing and g.wing[2] == name then return g.wing end
			end
		end
	end
	if lastPart and lastPart.key == inst.key then return wing(lastPart.order) end
	return nil
end

-- A boss down in a place in parts: its part is the last one, and the floor
-- you stand on is that part's (or no part's, once two parts share it).
local function notePart(name)
	local inst = M.Instance()
	local J = BP.Journal
	if not (inst and J and J.WingOf) then return end
	for _, b in ipairs(inst.bosses or {}) do
		if b.name and string.lower(b.name) == name then
			local w = J.WingOf(inst, b)
			if not w then return end
			lastPart = { key = inst.key, order = w[1] }
			local map = playerMap()
			if map then
				local floors = partFloors(inst.key)
				if floors[map] == nil then floors[map] = w[1]
				elseif floors[map] ~= w[1] then floors[map] = false end
			end
			return
		end
	end
end

-- The drop chance of an item from a boss, from the Codex's sources.
local function chanceOf(id, npc)
	local C = codex()
	local rec = C and C.Item and C.Item(id)
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "drop" and (not npc or s.npc == npc) and s.chance then return s.chance end
	end
end

M.ChanceOf = chanceOf

-- Upgrades that drop in inst, best first: your plan's picks (planned = true),
-- then the rest (lasting ones first, then the bigger gain). Each: { item,
-- pct, points, slot, boss, chance, planned, atLevel, lasts }.
local dcache = {}
function M.DungeonUpgrades(inst)
	inst = inst or M.Instance()
	if not inst then return {} end
	local s = BP.Settings()
	-- Every boss's drops, not only the Codex's 30 (Journal's index, read a slice a frame).
	local J = BP.Journal
	local ready = J and J.TrashReady and J.TrashReady()
	if J and J.BuildTrash and not ready then J.BuildTrash() end
	local key = tostring(inst.key) .. ":" .. level() .. ":" .. tostring(s.minUpgrade) .. ":" .. tostring(BP.EffectiveSpecMode()) .. ":" .. tostring(BP.LastPlan) .. ":" .. tostring(ready)
	if dcache.key == key then return dcache.list end
	local picks, out, seen = planPicks(), {}, {}
	for _, boss in ipairs(inst.bosses or {}) do
		for _, id in ipairs(BP.Journal and BP.Journal.BossItems and BP.Journal.BossItems(boss) or boss.items or {}) do
			if not seen[id] then
				seen[id] = true
				local planned = picks[id]
				-- Up to three levels ahead: it drops now, you wear it soon.
				local r = M.Judge(id, 3)
				if planned and not r then
					r = { item = id, pct = planned.gainPct, points = planned.value, slot = planned.slot and planned.slot.label or "" }
				end
				if r then
					r.boss, r.bossNpc, r.chance, r.planned = boss.name, boss.npc, chanceOf(id, boss.npc), planned and true or nil
					r.rank, r.picked = M.PlanRank(id)
					out[#out + 1] = r
				end
			end
		end
	end
	-- A pick the Codex gives this instance without a boss list for it.
	for id, e in pairs(picks) do
		local row = e.src and e.src.row
		if not seen[id] and row and row.instance == inst.key then
			out[#out + 1] = { item = id, pct = e.gainPct, points = e.value, slot = e.slot and e.slot.label or "", planned = true,
				boss = row.label, chance = row.chance, rank = (M.PlanRank(id)), picked = true }
		end
	end
	table.sort(out, function(a, b)
		-- Your picks first, then the slot's BiS, then its 2nd, then the rest.
		if (a.picked or false) ~= (b.picked or false) then return a.picked or false end
		if (a.rank or 9) ~= (b.rank or 9) then return (a.rank or 9) < (b.rank or 9) end
		if BP.Zone and BP.Zone.Better then
			return BP.Zone.Better({ lasts = a.lasts, pct = a.pct, quest = a.item }, { lasts = b.lasts, pct = b.pct, quest = b.item })
		end
		return (a.pct or 1e9) > (b.pct or 1e9)
	end)
	dcache.key, dcache.list = key, out
	return out
end
function M.ClearDungeon() dcache = {}; M.lootCache = nil end

-- Every drop in inst for your spec, boss by boss: { { name, npc, killed,
-- items = { { item, slot, chance, atLevel, up } } } }. An item is for you
-- when your class can wear it and Forever Leveling BiS gives it a score for
-- your spec; `up` is its upgrade (M.Judge's answer, as DungeonUpgrades has
-- it, planned or not) or nil: not an upgrade. Upgrades first in each boss,
-- then the rest by score. A pick the Codex places here without a boss: under
-- "Elsewhere in here".
function M.DungeonLoot(inst)
	inst = inst or M.Instance()
	if not inst then return {} end
	local IDB = Polestar and Polestar.ItemDB
	local _, classFile = UnitClass("player")
	local lv = level()
	local ups = {}
	for _, r in ipairs(M.DungeonUpgrades(inst)) do ups[r.item] = r end
	local Jn = BP.Journal
	if Jn and Jn.TrashReady and not Jn.TrashReady() then
		Jn.BuildTrash(function()
			M.lootCache = nil
			if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
		end)
	end
	local key = tostring(inst.key) .. ":" .. lv .. ":" .. tostring(dcache.key) .. ":" .. tostring(Jn and Jn.TrashReady and Jn.TrashReady())
	if M.lootCache and M.lootCache.key == key then
		for _, b in ipairs(M.lootCache.list) do b.killed = M.Killed(b.name) end
		return M.lootCache.list
	end
	local out, seen = {}, {}
	local function entry(id, chance)
		local it = IDB and IDB.Get and IDB.Get(id)
		local group = it and BP.INV_GROUP[it.inv]
		if not group then return nil end
		local req = it.req or 0
		if not BP.Usable(it, classFile, math.max(lv, req)) then return nil end
		local score = ups[id] and 1e9 or BP.SpecScore(id)
		if not score then return nil end
		local rank, picked = M.PlanRank(id)
		return { item = id, slot = LABEL[group] or group, chance = chance, atLevel = req > lv and req or nil, up = ups[id], score = score, rank = rank, picked = picked }
	end
	local function sorted(items)
		table.sort(items, function(a, b)
			-- Your picks first, then the slot's BiS, its 2nd, then the other upgrades.
			if (a.picked or false) ~= (b.picked or false) then return a.picked or false end
			if (a.rank or 9) ~= (b.rank or 9) then return (a.rank or 9) < (b.rank or 9) end
			if (a.up ~= nil) ~= (b.up ~= nil) then return a.up ~= nil end
			if a.up and b.up then
				return (a.up.pct or 1e9) > (b.up.pct or 1e9)
			end
			if a.score ~= b.score then return a.score > b.score end
			return a.item < b.item
		end)
		return items
	end
	for _, boss in ipairs(inst.bosses or {}) do
		local items = {}
		for _, id in ipairs(BP.Journal and BP.Journal.BossItems and BP.Journal.BossItems(boss) or boss.items or {}) do
			if not seen[id] then
				seen[id] = true
				local e = entry(id, chanceOf(id, boss.npc))
				if e then items[#items + 1] = e end
			end
		end
		out[#out + 1] = { name = boss.name, npc = boss.npc, items = sorted(items), killed = M.Killed(boss.name) }
	end
	-- The trash: its mobs' drops (the Dungeons tab's index), after the bosses.
	local t = Jn and Jn.Trash and Jn.Trash(inst)
	if t then
		local items = {}
		for _, id in ipairs(t.items) do
			if not seen[id] then
				seen[id] = true
				local e = entry(id, chanceOf(id, t.npcOf[id]))
				if e then
					e.mob, e.npc = t.mobOf[id], t.npcOf[id]
					-- Not among the bosses' upgrades: judged here.
					if not e.up then
						local r = M.Judge(id, 3)
						if r then
							r.boss, r.bossNpc, r.chance = e.mob, e.npc, e.chance
							e.up, e.score = r, 1e9
						end
					end
					items[#items + 1] = e
				end
			end
		end
		if #items > 0 then out[#out + 1] = { name = "Trash", trash = true, items = sorted(items), killed = false } end
	end
	local rest = {}
	for id, r in pairs(ups) do
		if not seen[id] then rest[#rest + 1] = { item = id, slot = r.slot, chance = r.chance, up = r, score = 1e9 } end
	end
	if #rest > 0 then out[#out + 1] = { name = "Elsewhere in here", items = sorted(rest) } end
	M.lootCache = { key = key, list = out }
	return out
end

-- Bosses killed in this visit, by name (the game's encounter events). Kept
-- through a death's run back; another dungeon starts over.
local killed = {}
function M.Killed(name)
	return name and killed[string.lower(name)] or false
end
function M.MarkKilled(name)
	name = BP.Known(name)
	if type(name) ~= "string" then return end
	killed[string.lower(name)] = true
	pcall(notePart, string.lower(name))
	if M.PartMoved then M.PartMoved() end
	if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
end
function M.ForgetKills() killed = {}; lastPart = nil end

-- On the way in: one line in chat.
local lastInstance
local function onEnter()
	local inst = M.Instance()
	if not inst then
		lastInstance = nil -- kills stay: a death's run back comes in again
		if BP.Tracker and BP.Tracker.LeftInstance then BP.Tracker.LeftInstance() end
		return
	end
	if inst.key == lastInstance then return end
	lastInstance = inst.key
	if M.killsIn ~= inst.key then M.ForgetKills(); M.killsIn = inst.key end
	if BP.Tracker and BP.Tracker.EnteredInstance then BP.Tracker.EnteredInstance() end
	if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
	if BP.ChatLevel() ~= "all" then return end
	local ups = M.DungeonUpgrades(inst)
	if #ups == 0 then return end
	local planned, bits = 0, {}
	for _, r in ipairs(ups) do if r.planned then planned = planned + 1 end end
	local hints = BP.Zone and BP.Zone.Hints and BP.Zone.Hints()
	-- Your picks (and a slot's BiS, picked or not) first, by name: their
	-- rank, where they drop and how often.
	local RANK = { "BiS", "2nd" }
	local lead = {}
	for _, r in ipairs(ups) do
		if r.picked or r.rank == 1 then
			local where = r.boss and (r.chance and string.format("%s, %.0f%%", r.boss, r.chance) or r.boss)
			local label = r.rank and (RANK[r.rank] or (r.rank == 3 and "3rd" or (r.rank .. "th")))
			local tag = (r.picked and "your pick" or "") .. (label and ((r.picked and ", " or "") .. label) or "")
			lead[#lead + 1] = (hints and r.slot or (r.slot .. " " .. itemLink(r.item))) .. " (" .. tag .. (where and ("; " .. where) or "") .. ")"
			r._lead = true
		end
	end
	local others = 0 -- upgrades past the plan's leads, worth a run (not below your plan's picks)
	for _, r in ipairs(ups) do
		if not r._lead and not M.BelowPlan(r.item) then others = others + 1 end
	end
	for _, r in ipairs(ups) do
		if #bits >= 3 then break end
		if not r._lead and not M.BelowPlan(r.item) then
			local gain = BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points })
			bits[#bits + 1] = (hints and r.slot or itemLink(r.item)) .. " " .. gain .. (r.rank == 2 and " 2nd" or "") .. (r.boss and (" (" .. r.boss .. ")") or "")
		end
	end
	for _, r in ipairs(ups) do r._lead = nil end
	local head = inst.name .. ": "
	if #lead > 0 then
		head = head .. table.concat(lead, ", ") .. (#lead == 1 and " drops here" or " drop here")
		local rest = others
		if rest > 0 then head = head .. "  ·  " .. rest .. (rest == 1 and " more upgrade: " or " more upgrades: ") .. table.concat(bits, "; ") end
		BP.Note(head)
	else
		BP.Note(head .. #ups .. (#ups == 1 and " upgrade drops" or " upgrades drop") .. " here"
			.. (planned > 0 and (", " .. planned .. " on your plan") or "") .. "  ·  " .. table.concat(bits, "; "))
	end
end
M.OnEnter = onEnter

---------------------------------------------------------------------------
-- Loot rolls
---------------------------------------------------------------------------

-- The line for a roll's item: "Plan pick: Legs +23%", "Upgrade: +12% Legs",
-- or nil (not for you, or under your Upgrade at least).
function M.RollText(id)
	if not id then return nil end
	local rank = M.PlanRank(id)
	local tag = rank == 1 and "BiS" or rank == 2 and "2nd best" or nil
	local pick = planPicks()[id]
	if pick then
		return "|c" .. BP.Hex("accent") .. "BiS Path  Your pick" .. (tag and (", " .. tag) or "") .. "|r  "
			.. (pick.slot and pick.slot.label or "") .. " " .. BP.GainText(pick) .. "  ·  Need"
	end
	-- The slot's BiS or 2nd that isn't your pick: say so, with its gain.
	if tag then
		local up = M.Judge(id, 5)
		local slot
		for _, e in ipairs(BP.LastPlan and BP.LastPlan.slots or {}) do
			for _, tid in ipairs(e.top or {}) do if tid == id then slot = e.slot and e.slot.label end end
		end
		return "|c" .. BP.Hex("accent") .. "BiS Path  " .. tag .. "|r" .. (slot and (" for " .. slot) or "")
			.. (up and ("  " .. BP.GainText({ gainPct = up.pct, newSlot = up.pct == nil, value = up.points })) or "")
			.. "  ·  not your plan's pick"
	end
	local r = M.Judge(id, 5)
	if not r then return nil end
	local gain = BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points })
	return "|c" .. BP.Hex("accent") .. "BiS Path|r  " .. gain .. " " .. r.slot
		.. (r.atLevel and (" at " .. r.atLevel) or "") .. (r.lasts and (", lasts to " .. r.lasts) or "")
end

local rolls = {} -- rollID -> text
local rollFrame
local function drawRolls()
	local ids = {}
	for id in pairs(rolls) do ids[#ids + 1] = id end
	table.sort(ids)
	local lines = {}
	for _, id in ipairs(ids) do lines[#lines + 1] = rolls[id] end
	local container = GroupLootContainer or GroupLootFrame1
	if #lines == 0 then
		if rollFrame then rollFrame:Hide() end
		return
	end
	if not container then return end
	if not rollFrame then
		rollFrame = CreateFrame("Frame", nil, UIParent)
		rollFrame:SetFrameStrata("DIALOG")
		rollFrame.bg = rollFrame:CreateTexture(nil, "BACKGROUND")
		rollFrame.bg:SetAllPoints()
		rollFrame.bg:SetColorTexture(BP.Color("bg"))
		rollFrame.text = rollFrame:CreateFontString(nil, "OVERLAY")
		BP.Font(rollFrame.text, "small")
		rollFrame.text:SetJustifyH("LEFT")
		rollFrame.text:SetPoint("TOPLEFT", 6, -4)
	end
	rollFrame.text:SetText(table.concat(lines, "\n"))
	rollFrame:SetSize(math.max(180, rollFrame.text:GetStringWidth() + 12), rollFrame.text:GetStringHeight() + 8)
	rollFrame:ClearAllPoints()
	-- Above the rolls: Polestar puts its party-loot lines below them.
	rollFrame:SetPoint("BOTTOMLEFT", container, "TOPLEFT", 0, 4)
	rollFrame:Show()
end
M.RollLines = function()
	local out = {}
	for _, t in pairs(rolls) do out[#out + 1] = t end
	return out
end

local function onRoll(rollID)
	if BP.Settings().rollTips == false then return end
	local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
	local text = M.RollText(idOf(link))
	if not text then return end
	if GroupLootContainer or GroupLootFrame1 then
		rolls[rollID] = text
		drawRolls()
		-- The roll ends on its own (CANCEL_LOOT_ROLL); a minute at most.
		if C_Timer and C_Timer.After then C_Timer.After(65, function() rolls[rollID] = nil; drawRolls() end) end
	else
		BP.Note((link or "") .. "  " .. text)
	end
end
M.OnRoll = onRoll

---------------------------------------------------------------------------
-- Keep: picks and reagents in your bags
---------------------------------------------------------------------------

-- itemId -> why it is kept: { pick = entry } or { reagent = n, of = entry }.
function M.Kept()
	local out = {}
	for id, e in pairs(planPicks()) do
		out[id] = { pick = e }
		local row = e.src and e.src.row
		if row and row.type == "craft" and BP.Reagents then
			for _, r in ipairs(BP.Reagents(id, row.src and row.src.spell) or {}) do
				if r.item and not out[r.item] then out[r.item] = { reagent = r.count or 1, of = e } end
			end
		end
	end
	return out
end

function M.KeepText(id)
	if IsEquippedItem and IsEquippedItem(id) then return nil end
	local k = M.Kept()[id]
	if not k then return nil end
	if k.pick then
		local e = k.pick
		return "Keep: a pick of your plan", (e.slot and e.slot.label or "") .. " " .. BP.GainText(e)
	end
	return "Keep: a reagent for a pick", tostring(k.reagent) .. " for " .. itemName(k.of.pick.id)
end

local function bagCounts(filter)
	local out = {}
	local Ctr = C_Container
	local numSlots = (Ctr and Ctr.GetContainerNumSlots) or GetContainerNumSlots
	local info = Ctr and Ctr.GetContainerItemInfo
	if not numSlots then return out end
	for bag = 0, 4 do
		for slot = 1, numSlots(bag) or 0 do
			local id, n
			if info then
				local i = info(bag, slot)
				if type(i) == "table" then id, n = i.itemID, i.stackCount end
			elseif GetContainerItemID then
				id = GetContainerItemID(bag, slot)
				n = id and select(2, GetContainerItemInfo(bag, slot)) or nil
			end
			if id and (not filter or filter[id]) then out[id] = (out[id] or 0) + (n or 1) end
		end
	end
	return out
end
M.BagCounts = bagCounts

local function sellPrice(id)
	if not GetItemInfo then return 1 end
	local p = select(11, GetItemInfo(id))
	return p or 1
end

-- At a vendor, what you hold that you'd better not sell: in chat, once.
local atMerchant, snap = false, nil
local function onMerchant()
	if BP.Settings().keepWarn == false then return end
	atMerchant = true
	local kept = M.Kept()
	snap = bagCounts(kept)
	local names = {}
	for id in pairs(snap) do
		if sellPrice(id) > 0 then names[#names + 1] = itemName(id) end
	end
	table.sort(names)
	if #names > 0 then
		BP.Note("|c" .. BP.Hex("warning") .. "Don't sell|r: " .. table.concat(names, ", ") .. " (your plan needs "
			.. (#names == 1 and "it" or "them") .. ").", true)
	end
end

-- The buyback entry for an item, newest first: index, price.
local function buybackFor(id)
	if not (GetNumBuybackItems and GetBuybackItemLink and GetBuybackItemInfo) then return nil end
	for i = GetNumBuybackItems() or 0, 1, -1 do
		if idOf(GetBuybackItemLink(i)) == id then
			local _, _, price = GetBuybackItemInfo(i)
			return i, tonumber(price) or 0
		end
	end
end

local function askBuyback(id)
	if not StaticPopupDialogs or not StaticPopup_Show then
		BP.Print("You sold " .. itemLink(id) .. ", which your plan needs: buy it back from the vendor's Buyback tab.")
		return
	end
	StaticPopupDialogs.BISPATH_BUYBACK = StaticPopupDialogs.BISPATH_BUYBACK or {
		text = "BiS Path: you sold %s, which your plan needs. Buy it back?",
		button1 = YES or "Yes", button2 = NO or "No",
		OnAccept = function(_, data)
			local i, price = buybackFor(data)
			if not i then BP.Print("It is no longer in the vendor's buyback list.")
			elseif (GetMoney and GetMoney() or 0) < price then BP.Print("Not enough money to buy it back.")
			elseif BuybackItem then BuybackItem(i) end
		end,
		timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	}
	local dlg = StaticPopup_Show("BISPATH_BUYBACK", itemName(id))
	if dlg then dlg.data = id end
end

-- After each bag change at a vendor: a kept item gone and in the buyback list.
local function onBags()
	if not (atMerchant and snap) then return end
	local kept = M.Kept()
	local now = bagCounts(kept)
	for id, n in pairs(snap) do
		if (now[id] or 0) < n and buybackFor(id) then askBuyback(id); break end
	end
	snap = now
end

-- The game's delete dialog: a warning in chat when it is a kept item.
local function onDelete(name)
	if BP.Settings().keepWarn == false or not name then return end
	for id in pairs(M.Kept()) do
		if itemName(id) == name and (bagCounts({ [id] = true })[id] or 0) > 0 then
			BP.Note("|c" .. BP.Hex("danger") .. "Careful|r: " .. name .. " is one your plan needs.", true)
			return
		end
	end
end
M.OnMerchant, M.OnBags, M.OnDelete = onMerchant, onBags, onDelete
M.MerchantClosed = function() atMerchant, snap = false, nil end

---------------------------------------------------------------------------
-- Drift: something better equipped makes a pick pointless
---------------------------------------------------------------------------

local PAIRS = { [11] = { 11, 12 }, [12] = { 11, 12 }, [13] = { 13, 14 }, [14] = { 13, 14 }, [16] = { 16, 17 }, [17] = { 16, 17 } }

-- Picks for the slot(s) just changed that are no longer worth it: they leave
-- the plan (as under Upgrade at least), and chat says which. Returns them.
function M.CheckDrift(invSlot)
	local plan = BP.LastPlan
	local FLB = BP.FLB()
	if not (plan and FLB and FLB.GetGain and invSlot) then return {} end
	local slots = {}
	for _, s in ipairs(PAIRS[invSlot] or { invSlot }) do slots[s] = true end
	local worn = GetInventoryItemID and GetInventoryItemID("player", invSlot)
	local IDB = Polestar and Polestar.ItemDB
	local dropped = {}
	for _, e in ipairs(plan.slots or {}) do
		local id = e.pick and e.pick.id
		if id and e.slot and slots[e.slot.inv] and not e.have and not e.small and id ~= worn
			and not e.pick.wish and not e.pick.pinned and not (IsEquippedItem and IsEquippedItem(id)) then
			local it = IDB and IDB.Get and IDB.Get(id)
			local later = it and (it.req or 0) > level()
			-- Only on an answer: Forever Leveling BiS gives nil while it (or the
			-- item's data) is still loading, and that must not empty the plan.
			local okK, known = pcall(FLB.GetGain, id, nil, later and { later = true } or nil)
			local points, pct = nil, nil
			if okK and type(known) == "number" then points, pct = BP.UpgradeOf(id, later) end
			if okK and type(known) == "number" and not (BP.WorthIt and BP.WorthIt(points, pct)) then
				e.small, e.passedBy, e.gainPct = true, worn, pct
				dropped[#dropped + 1] = e
			end
		end
	end
	if #dropped > 0 then
		local names = {}
		for _, e in ipairs(dropped) do names[#names + 1] = itemLink(e.pick.id) .. " (" .. (e.slot.label or "") .. ")" end
		BP.Note("You equipped " .. (worn and itemLink(worn) or "something better") .. ": "
			.. table.concat(names, ", ") .. (#dropped == 1 and " is" or " are") .. " no longer worth it and "
			.. (#dropped == 1 and "leaves" or "leave") .. " the plan.", true)
		if BP.SavePlan then pcall(BP.SavePlan, plan) end
		if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
		if BP.RefreshPlanView then pcall(BP.RefreshPlanView) end
	end
	return dropped
end

---------------------------------------------------------------------------
-- Progress: your gear, level by level
---------------------------------------------------------------------------

local GEAR = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

-- What you wear, scored by Forever Leveling BiS for the spec(s) you plan for:
-- the sum over your slots, averaged over the lines. nil without its API.
function M.GearScore()
	local FLB = BP.FLB()
	if not (FLB and FLB.ScoreItem and GetInventoryItemLink) then return nil end
	-- The plan's spec lines (BP.PlanLines): a spec FLBiS has no line for, by its weights.
	local lines = BP.PlanLines and BP.PlanLines() or { false }
	local IDB = Polestar and Polestar.ItemDB
	local total = 0
	for _, idx in ipairs(lines) do
		local w
		if type(idx) == "table" then
			local _, classFile = UnitClass("player")
			local okW, got = pcall(FLB.GetWeights or function() end, classFile, idx.weights, level())
			w = okW and type(got) == "table" and got or {}
		end
		for _, inv in ipairs(GEAR) do
			local link = GetInventoryItemLink("player", inv)
			if link then
				if w then
					local rec = IDB and IDB.Get and IDB.Get(tonumber(link:match("item:(%d+)")) or 0)
					if rec and BP.RoughScore then total = total + BP.RoughScore(rec, w) end
				else
					local ok, sc = pcall(FLB.ScoreItem, link, inv == 17, idx or nil)
					if ok and type(sc) == "number" then total = total + sc end
				end
			end
		end
	end
	return total / #lines
end

local function progress()
	local s = BP.Settings()
	s.progress = s.progress or { levels = {}, got = 0 }
	s.progress.levels = s.progress.levels or {}
	return s.progress
end
M.Progress = progress

-- A pick arrived (the tracker's "Got it"): counted toward this level.
function M.NoteGot() local p = progress(); p.got = (p.got or 0) + 1; if BP.Journey then BP.Journey.NoteGot() end end

-- The level's mark, and the line comparing it with the level before.
function M.MarkLevel(lv)
	local score = M.GearScore()
	if not score or score <= 0 then return nil end
	local p = progress()
	local prev, prevLevel
	for l, sc in pairs(p.levels) do
		if l < lv and (not prevLevel or l > prevLevel) then prev, prevLevel = sc, l end
	end
	p.levels[lv] = score
	local got = p.got or 0
	p.got = 0
	if not prev or prev <= 0 then return nil end
	local pct = (score - prev) / prev * 100
	local text = string.format("gear %s%d%% %s than at level %d", pct >= 0 and "+" or "", math.floor(pct + 0.5),
		pct >= 0 and "better" or "weaker", prevLevel)
	if got > 0 then text = text .. string.format(" (%d %s from your plan)", got, got == 1 and "pick" or "picks") end
	return text
end

-- /bpath progress: each level you marked, and the whole way.
function M.PrintProgress()
	local p = progress()
	local lv = level()
	local now = M.GearScore()
	if not now then BP.Print("Gear progress needs Forever Leveling BiS.") return end
	local first, firstLevel, last, lastLevel
	for l, sc in pairs(p.levels) do
		if not firstLevel or l < firstLevel then first, firstLevel = sc, l end
		if l < lv and (not lastLevel or l > lastLevel) then last, lastLevel = sc, l end
	end
	if not first then
		p.levels[lv] = now
		BP.Print("Gear progress: marked now, at level " .. lv .. ". Each new level is compared with it.")
		return
	end
	local function pct(a) return math.floor((now - a) / a * 100 + 0.5) end
	if last then BP.Print(string.format("Gear since level %d: %+d%%", lastLevel, pct(last))) end
	if firstLevel ~= lastLevel then BP.Print(string.format("Gear since level %d: %+d%%", firstLevel, pct(first))) end
	if (p.got or 0) > 0 then BP.Print(p.got .. " plan " .. (p.got == 1 and "pick" or "picks") .. " this level.") end
end

-- A new level: one line, the gear's progress with what the level opened and
-- closed here (Zone.OnLevel puts them together).
local function onLevel(newLevel)
	local gear = M.MarkLevel(newLevel)
	if BP.Zone and BP.Zone.OnLevel then BP.Zone.OnLevel(newLevel, gear)
	elseif gear then BP.Note("Level " .. newLevel .. ": " .. gear) end
end
M.OnLevel = onLevel

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "MERCHANT_SHOW",
	"MERCHANT_CLOSED", "BAG_UPDATE_DELAYED", "DELETE_ITEM_CONFIRM", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
	"ZONE_CHANGED", "ZONE_CHANGED_INDOORS" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local driftPending = {}
-- Walking into another part (a new area or floor): the tracker's Here tab
-- and the Dungeons tab follow.
local shownPart
local function partMoved()
	local inst = M.Instance()
	local ok, p = pcall(M.PartHere, inst)
	local now = (inst and ok and p) and (inst.key .. "#" .. p[1]) or nil
	if now == shownPart then return end
	shownPart = now
	if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
	if BP.Journal and BP.Journal.PartMoved then BP.Journal.PartMoved() end
end
M.PartMoved = partMoved
ev:SetScript("OnEvent", function(_, event, a1)
	if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
		partMoved()
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		M.ClearDungeon()
		after(3, onEnter)
	elseif event == "START_LOOT_ROLL" then onRoll(a1)
	elseif event == "CANCEL_LOOT_ROLL" then rolls[a1] = nil; drawRolls()
	elseif event == "MERCHANT_SHOW" then onMerchant()
	elseif event == "MERCHANT_CLOSED" then M.MerchantClosed()
	elseif event == "BAG_UPDATE_DELAYED" then onBags()
	elseif event == "DELETE_ITEM_CONFIRM" then onDelete(a1)
	elseif event == "PLAYER_EQUIPMENT_CHANGED" then
		M.ClearDungeon()
		local slot = tonumber(a1)
		-- After the client settles (a swap is two changes).
		if slot and not driftPending[slot] then
			driftPending[slot] = true
			after(1, function() driftPending[slot] = nil; pcall(M.CheckDrift, slot) end)
		end
	elseif event == "PLAYER_LEVEL_UP" then
		M.ClearDungeon()
		after(2.5, function() onLevel(tonumber(a1) or level()) end)
	end
end)
BP.On("PLAN", function() M.ClearDungeon() end)
-- The first mark, so the next level has something to compare with.
BP.On("LOGIN", function()
	after(5, function()
		local p = progress()
		if p.levels[level()] == nil then
			local sc = M.GearScore()
			if sc and sc > 0 then p.levels[level()] = sc end
		end
	end)
end)

-- Item tooltips (through Polestar's hooks): "Keep: a pick of your plan".
BP.On("LOADED", function()
	local H = Polestar and Polestar.Hooks
	if not (H and H.ItemLines) then return end
	H.ItemLines("bispath", function(tooltip, _, id)
		if BP.Settings().keepWarn == false or not id then return end
		local left, right = M.KeepText(id)
		if not left then return end
		local add = H.AddLine or function(tt, l, rt) tt:AddDoubleLine(l, rt) end
		local r, g, b = BP.Color("accent")
		add(tooltip, "|cffe6ba66BiS Path|r " .. left, right, 1, 1, 1, r, g, b)
	end)
end)

-- A boss down: ENCOUNTER_END (success) or BOSS_KILL name it.
do
	local kev = CreateFrame("Frame")
	for _, e in ipairs({ "ENCOUNTER_END", "BOSS_KILL" }) do pcall(kev.RegisterEvent, kev, e) end
	kev:SetScript("OnEvent", function(_, event, _, name, _, _, success)
		if event == "BOSS_KILL" or BP.Known(success) == 1 then M.MarkKilled(name) end
	end)
end
