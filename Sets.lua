-- Dungeon and raid item sets (Vestments of the Devout, Prophecy, ...) for the
-- Dungeons tab's Sets view: each set with a piece that drops in a dungeon or
-- raid and that you can wear, its pieces, where each drops, which you have,
-- and pins: a piece pinned to its slot is what Optimize plans for that slot.
--
-- No set data ships with BiS Path: the sets are read from the game as the
-- loot Polestar's Codex lists is looked at (an item's set: GetItemInfo's
-- set id; the set's name: C_Item.GetItemSetInfo), once a session, a slice a
-- frame. Forever's Tier 0.5 pieces come from their class's chain quest
-- (Forever.lua's map), listed under it.
local _, ns = ...
local BP = ns.BP

local S = {}
BP.Sets = S

local index, building, waiting, pending = nil, false, {}, {}
local partial -- the index while it's built: items the game loads meanwhile go in it
local BUDGET = 3 -- ms a frame (as Journal's trash index)

local function codex() return Polestar and Polestar.Codex end
local function itemDB(id)
	local IDB = Polestar and Polestar.ItemDB
	return IDB and IDB.Get and IDB.Get(id)
end

-- The slot order sets are shown in (the paper doll's).
local ORDER = { head = 1, neck = 2, shoulder = 3, back = 4, chest = 5, wrist = 6, hands = 7, waist = 8, legs = 9, feet = 10,
	finger = 11, trinket = 12, w2h = 13, w1h = 13, wmh = 13, woh = 14, shield = 14, held = 14, ranged = 15 }

-- An item's set id, or false when it has none, or nil while the game hasn't
-- loaded the item (asked for: GET_ITEM_INFO_RECEIVED answers).
local function setOf(id)
	local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not Info then return false end
	local r = { pcall(Info, id) }
	if not r[1] then return false end
	if r[2] == nil then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	local sid = r[17]
	return (type(sid) == "number" and sid > 0) and sid or false
end

local function setName(sid, fallback)
	local Info = C_Item and C_Item.GetItemSetInfo
	local ok, name = pcall(Info or function() end, sid)
	return (ok and type(name) == "string" and name ~= "") and name or fallback
end

-- Every dungeon and raid drop: { id, inst (Codex record), from = { name, npc }, chance, trash }.
local function drops()
	local out = {}
	local J = BP.Journal
	for _, kind in ipairs({ "dungeon", "raid" }) do
		for _, e in ipairs(J and J.Instances(kind) or {}) do
			for _, b in ipairs(e.rec.bosses or {}) do
				for _, id in ipairs(b.items or {}) do out[#out + 1] = { id = id, inst = e.rec, from = { name = b.name, npc = b.npc } } end
			end
			local t = J.Trash and J.Trash(e.rec)
			for _, id in ipairs(t and t.items or {}) do
				out[#out + 1] = { id = id, inst = e.rec, from = { name = t.mobOf[id] or "Trash", npc = t.npcOf[id] }, trash = true }
			end
		end
	end
	-- Forever's Tier 0.5 sets (Virtuous, Sorcerer's, ...): from their class's
	-- chain quest (Forever.lua), each piece under the stage that gives it.
	local T05 = BP.Forever and BP.Forever.T05
	if T05 then
		local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
		local chain = { key = "t05", name = "Tier 0.5 quest chain", kind = "dungeon" }
		local C = Polestar and Polestar.Codex
		for id, q in pairs(T05) do
			local quest = q[side] or q.A or q.H
			local okQ, rec = pcall(function() return C and C.Quest(quest) end)
			out[#out + 1] = { id = id, inst = chain, from = { name = (okQ and rec and rec.title) or "a chain quest", quest = quest }, quest = true }
		end
	end
	return out
end

local function add(idx, d, sid)
	local set = idx.sets[sid]
	if not set then
		set = { id = sid, items = {}, src = {}, places = {}, kind = "dungeon" }
		idx.sets[sid] = set
	end
	local chance = (not d.quest) and BP.Moments and BP.Moments.ChanceOf and BP.Moments.ChanceOf(d.id, d.from.npc) or nil
	local cur = set.src[d.id]
	if not cur then
		set.items[#set.items + 1] = d.id
	end
	-- A piece from several places: the likeliest drop.
	if not cur or (chance or 0) > (cur.chance or 0) then
		set.src[d.id] = { inst = d.inst, from = d.from, chance = chance, trash = d.trash, quest = d.quest }
	end
	set.places[d.inst.name] = true
	if d.inst.kind == "raid" then set.kind = "raid" end
end

-- Build the index (each drop's set), then call `done`.
function S.Build(done)
	if index then if done then done() end return end
	if done then waiting[#waiting + 1] = done end
	if building then return end
	local J = BP.Journal
	if not (codex() and J) then return end
	-- Trash first: its drops are pieces too (Devout Bracers: Stratholme's mobs).
	if J.TrashReady and not J.TrashReady() then
		J.BuildTrash(function() S.Build() end)
		return
	end
	building = true
	local list, i, idx = drops(), 1, { sets = {}, missing = 0 }
	partial = idx
	local clock = debugprofilestop
	local function step()
		local t0 = clock and clock() or 0
		while i <= #list do
			local d = list[i]
			local it = itemDB(d.id)
			if it and BP.INV_GROUP[it.inv] and (it.quality or 3) >= 2 then
				local sid = setOf(d.id)
				if sid then add(idx, d, sid)
				elseif sid == nil then pending[d.id] = d; idx.missing = idx.missing + 1 end
			end
			i = i + 1
			if clock and C_Timer and C_Timer.After and clock() - t0 > BUDGET and i <= #list then
				C_Timer.After(0, step)
				return
			end
		end
		index, building, partial = idx, false, nil
		local cbs = waiting
		waiting = {}
		for _, cb in ipairs(cbs) do pcall(cb) end
	end
	step()
end

function S.Ready() return index ~= nil end
function S.Forget() if not building then index = nil; pending = {} end end

-- An item the game had not loaded: in its set once it has.
local renderSoon = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id, ok)
	local d = pending[id]
	local idx = index or partial
	if not (d and idx) then return end
	pending[id] = nil
	if ok == false then return end
	local sid = setOf(id)
	if sid then
		add(idx, d, sid)
		if not renderSoon and C_Timer and C_Timer.After then
			renderSoon = true
			C_Timer.After(0.5, function()
				renderSoon = false
				if BP.Journal and BP.Journal.state.kind == "sets" then BP.Journal.Render(true) end
			end)
		end
	end
end)

---------------------------------------------------------------------------
-- What a set is for you
---------------------------------------------------------------------------

-- The classes a piece's tooltip names ("Classes: Priest"), or nil when it
-- names none (or the game hasn't the tooltip yet). Cached.
local classLine = {}
local function classesOf(id)
	if classLine[id] ~= nil then return classLine[id] or nil end
	local TT = C_TooltipInfo and C_TooltipInfo.GetItemByID
	local pat = ITEM_CLASSES_ALLOWED and ("^" .. ITEM_CLASSES_ALLOWED:gsub("%%s", "(.+)") .. "$")
	if not (TT and pat) then return nil end
	local ok, data = pcall(TT, id)
	if not (ok and data and data.lines) then return nil end
	for _, line in ipairs(data.lines) do
		local m = type(line.leftText) == "string" and line.leftText:match(pat)
		if m then classLine[id] = m; return m end
	end
	classLine[id] = false
	return nil
end

-- Whether you'd wear set `set`: a piece your class wears (its armour, as
-- FLBiS's Sets view), and no piece's tooltip naming other classes only.
local function forYou(set)
	local _, classFile = UnitClass("player")
	local mine = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
	local wear = false
	for _, id in ipairs(set.items) do
		local it = itemDB(id)
		if it and BP.Usable(it, classFile, math.max(60, it.req or 0)) then wear = true end
		local cls = classesOf(id)
		if cls and mine and not cls:find(mine, 1, true) then return false end
	end
	return wear
end

-- You have it: worn, in your bags or bank (as the game last saw it).
function S.Have(id)
	if C_Item and C_Item.IsEquippedItem and C_Item.IsEquippedItem(id) then return true end
	if IsEquippedItem and IsEquippedItem(id) then return true end
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, n = pcall(Count or function() return 0 end, id, true)
	return ok and (n or 0) > 0 or false
end

local function group(id)
	local it = itemDB(id)
	return it and BP.INV_GROUP[it.inv] or nil, it
end

-- The plan's slot a piece goes in (a ring or trinket: the first free one of the pair).
local WEAPON_SLOT = { w2h = "mainhand", w1h = "mainhand", wmh = "mainhand", woh = "offhand", shield = "offhand", held = "offhand", ranged = "ranged" }
function S.SlotKey(id)
	local g = group(id)
	if not g then return nil end
	if g == "finger" or g == "trinket" then
		local pins = BP.Settings().pins
		for _, k in ipairs({ g .. "1", g .. "2" }) do if pins[k] == id then return k end end
		return (pins[g .. "1"] and not pins[g .. "2"]) and (g .. "2") or (g .. "1")
	end
	return WEAPON_SLOT[g] or g
end

function S.SlotLabel(key)
	for _, sl in ipairs(BP.SLOTS) do if sl.key == key then return sl.label end end
	return key
end

function S.Pinned(id)
	for _, v in pairs(BP.Settings().pins) do if v == id then return true end end
	return false
end

-- A piece the plan's level is below: the plan goes to level 60 (Pre-raid
-- for a dungeon set's piece, Raid BiS, raids on, for a raid set's), or the
-- Optimize would leave the pin out. Returns the preset's name when it switched.
function S.Force60(id, kind)
	local it = itemDB(id)
	if not (it and (it.req or 0) > BP.TargetLevel()) then return nil end
	local mode = kind == "raid" and "bis" or "prebis"
	BP.SetTarget(mode)
	if BP.SyncControls then BP.SyncControls() end
	return mode == "bis" and "Raid BiS 60" or "Pre-raid 60"
end

-- Pin a piece to its slot (in place of what was pinned there), or unpin it.
-- `kind`: its set's ("dungeon" | "raid"), for S.Force60. `quiet`: no
-- Optimize (Pin missing runs it once for them all). Returns the slot key and
-- the preset switched to, if any.
function S.Pin(id, quiet, kind)
	local key = S.SlotKey(id)
	if not key then return end
	BP.Settings().pins[key] = id
	local forced = S.Force60(id, kind)
	if forced and not quiet then BP.Print("Your plan is now for level 60 (" .. forced .. "): the piece needs level " .. itemDB(id).req .. ".") end
	if not quiet and BP.RunOptimize then BP.RunOptimize() end
	return key, forced
end

function S.Unpin(id)
	local pins = BP.Settings().pins
	for k, v in pairs(pins) do if v == id then pins[k] = nil end end
	if BP.RunOptimize then BP.RunOptimize() end
end

-- Every piece you don't have pinned, then one Optimize. Returns how many.
function S.PinMissing(set)
	local n, forced = 0, nil
	for _, id in ipairs(set.items) do
		if not S.Have(id) and not S.Pinned(id) then
			local _, f = S.Pin(id, true, set.kind)
			forced = forced or f
			n = n + 1
		end
	end
	if forced then BP.Print("Your plan is now for level 60 (" .. forced .. "), the level " .. set.name .. " is worn at.") end
	if n > 0 and BP.RunOptimize then BP.RunOptimize() end
	return n
end

-- Your sets: { id, name, kind, items (slot order), src, have, pinned, req,
-- hi (the highest level a piece needs), places (names) }, dungeon sets
-- first, then by level and name. Empty until S.Build has run.
function S.List()
	local out = {}
	for sid, set in pairs(index and index.sets or {}) do
		if #set.items >= 2 and forYou(set) then
			local first = itemDB(set.items[1])
			local e = { id = sid, kind = set.kind, src = set.src, items = {}, have = 0, pinned = 0, places = {} }
			for _, id in ipairs(set.items) do e.items[#e.items + 1] = id end
			table.sort(e.items, function(a, b)
				local ga, gb = group(a), group(b)
				local oa, ob = ORDER[ga] or 99, ORDER[gb] or 99
				if oa ~= ob then return oa < ob end
				return a < b
			end)
			for _, id in ipairs(e.items) do
				local it = itemDB(id)
				local r = it and it.req or 0
				e.req = math.min(e.req or r, r)
				e.hi = math.max(e.hi or r, r)
				if S.Have(id) then e.have = e.have + 1 end
				if S.Pinned(id) then e.pinned = e.pinned + 1 end
			end
			for name in pairs(set.places) do e.places[#e.places + 1] = name end
			table.sort(e.places)
			e.name = setName(sid, (first and BP.UIKit and BP.UIKit.itemName(set.items[1])) or ("Set " .. sid))
			out[#out + 1] = e
		end
	end
	table.sort(out, function(a, b)
		if a.kind ~= b.kind then return a.kind == "dungeon" end
		if (a.req or 0) ~= (b.req or 0) then return (a.req or 0) < (b.req or 0) end
		return a.name < b.name
	end)
	return out
end

---------------------------------------------------------------------------
-- The upgrade path of a Tier 0.5 set: how Dungeon Set 1 becomes Tier 0.5
---------------------------------------------------------------------------

-- Stage by the slot it upgrades (Forever.lua's T0.5 map, by slot): 1 wrist;
-- 2 hands, waist; 3 feet, legs, shoulders; 4 head, chest.
local STAGE_OF = { wrist = 1, hands = 2, waist = 2, feet = 3, legs = 3, shoulder = 3, head = 4, chest = 4 }

local function count(id)
	local n = 0
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, c = pcall(Count or function() return 0 end, id, true)
	if ok and type(c) == "number" then n = c end
	if n == 0 and S.Have(id) then n = 1 end
	return n
end

local function npcPlace(ids)
	local C = codex()
	local id = ids and ids[1]
	local ok, n = pcall(function() return id and C and C.Npc(id) end)
	if not (ok and n) then return nil end
	local zone
	local s = n.spawns and n.spawns[1]
	if s and s.map and BP.UIKit and BP.UIKit.zoneName then zone = BP.UIKit.zoneName(s.map) end
	return n.name, zone
end

-- The set's upgrade stages (nil: not a Tier 0.5 set): { intro, stages = {
-- { n, quest, title, npc, zone, from = { ids: Dungeon Set 1 pieces it takes },
-- to = { ids: this set's pieces it gives }, mats = { { id, count, have } },
-- chain = { done, total, step (title of the next one) }, state = "done" |
-- "now" | "later" } }, done }. From the stage quests themselves (Polestar's
-- Codex) and Polestar's chain progress.
function S.Path(set)
	local T05 = BP.Forever and BP.Forever.T05
	if not (T05 and set) then return nil end
	local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
	local byQuest, stages = {}, {}
	for _, id in ipairs(set.items) do
		local m = T05[id]
		local q = m and (m[side] or m.A or m.H)
		if q then
			local g = group(id)
			local st = byQuest[q]
			if not st then
				st = { n = STAGE_OF[g] or 5, quest = q, from = {}, to = {}, mats = {} }
				byQuest[q] = st
				stages[#stages + 1] = st
			end
			st.to[#st.to + 1] = id
		end
	end
	if #stages == 0 then return nil end
	table.sort(stages, function(a, b) return a.n < b.n end)
	local C = codex()
	local L = Polestar and Polestar.Lookup
	local done, prevQuest = 0, nil
	for _, st in ipairs(stages) do
		local ok, rec = pcall(function() return C and C.Quest(st.quest) end)
		rec = ok and rec or nil
		st.title = rec and rec.title or ("Quest " .. st.quest)
		st.npc, st.zone = npcPlace(rec and rec["end"] and rec["end"].npc)
		for _, o in ipairs(rec and rec.objectives or {}) do
			if o.type == "item" and o.id then
				if group(o.id) then st.from[#st.from + 1] = o.id
				else st.mats[#st.mats + 1] = { id = o.id, count = o.count or 1, have = count(o.id) } end
			end
		end
		-- The side chain before it, from Polestar: only its own part (after the
		-- stage before it, up to this one), steps done of all, the next one.
		local okP, prog = false, nil
		if L and L.ChainProgress then okP, prog = pcall(L.ChainProgress, st.quest) end
		local last
		if okP and type(prog) == "table" and type(prog.quests) == "table" then
			local list, from, to = prog.quests, 0, #prog.quests
			for i, e in ipairs(list) do
				if prevQuest and e.id == prevQuest then from = i end
				if e.id == st.quest then to = i end
			end
			local d, n, nextStep = 0, 0, nil
			for i = from + 1, to - 1 do
				local e = list[i]
				n = n + 1
				if e.state == "done" then d = d + 1 elseif not nextStep then nextStep = e end
			end
			st.chain = { done = d, total = n, step = nextStep and nextStep.title, stepWhy = nextStep and nextStep.why }
			last = list[to]
		end
		prevQuest = st.quest
		local K = Polestar and Polestar.Compat
		local finished = (last and last.state == "done") or (K and K.IsQuestCompleted and K.IsQuestCompleted(st.quest)) or false
		if not finished then
			finished = true
			for _, id in ipairs(st.to) do if not S.Have(id) then finished = false end end
		end
		st.finished = finished and true or false
		if st.finished then done = done + 1 end
	end
	local nowSet = false
	for _, st in ipairs(stages) do
		if st.finished then st.state = "done"
		elseif not nowSet then st.state, nowSet = "now", true
		else st.state = "later" end
	end
	return { stages = stages, done = done }
end
