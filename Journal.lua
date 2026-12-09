-- BiS Path's dungeon journal: the main window's Dungeons tab. Every dungeon
-- and raid in Polestar's Codex, boss by boss, with what each drops and what
-- it would be for you: an upgrade (and how much), gear for your spec that is
-- no gain, or not for you. A search finds an item, a boss or a place across
-- all of them.
--
-- Left: a search well, Dungeons | Raids, then the list (yours, for your
-- level, first). Right: the one chosen, its bosses as list headers and their
-- drops as rows; "For you" (the default) keeps to gear your class wears and
-- your spec values, "All drops" shows everything.
local _, ns = ...
local BP = ns.BP

local J = {}
BP.Journal = J

local K
local page, ui
local state = { kind = "dungeon", sel = nil, query = nil, all = false }
J.state = state -- for tests

local LIST_W, HEAD_H, INSET, GUTTER, TEXT_X = 232, 30, 16, 16, 44
local DROP_H, COL_FIT, COL_CHANCE, CHEV_W = 42, 120, 90, 20 -- a drop's row; its columns' widths
local MAX_HITS = 200 -- search rows shown at most

local function codex() return Polestar and Polestar.Codex end
local function Sets_Have(id) return BP.Sets and BP.Sets.Have(id) end
local function level() return UnitLevel("player") or 1 end

-- A wash (hover, selected, divider): ink at the look's alpha.
local function wash(t, name)
	local Th = Polestar and Polestar.Theme
	if Th and Th.Wash then
		local ok, r, g, b, a = pcall(Th.Wash, name)
		if ok and r then t:SetColorTexture(r, g, b, a or 1) return t end
	end
	t:SetColorTexture(1, 1, 1, ({ hover = 0.07, selected = 0.12 })[name] or 0.1)
	return t
end

local function legible(r, g, b)
	local Th = Polestar and Polestar.Theme
	if Th and Th.Legible and r then
		local ok, lr, lg, lb = pcall(Th.Legible, r, g, b)
		if ok and lr then return lr, lg, lb end
	end
	return r, g, b
end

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

-- Trash: what a place's other mobs (not its bosses) drop. The Codex keeps
-- drops on the items (each source names its mob and instance), so the index
-- is built from them once a session: first the items worth a look, cheaply
-- (green or better, gear your class wears: from the names list and Polestar's
-- item data), then those decoded a few dozen a frame, keeping the drops from
-- a place's non-boss mobs at 1% or better (the plan's floor: world drops at a
-- hundredth of a percent are no lead).
-- instance key -> { [itemId] = { npc, mob, chance } }
local trash, building, waiting = nil, false, {}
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
	local min = BP.MIN_CHANCE or 1
	local clock = debugprofilestop
	-- One item: gear your class wears? Then its drops from a place's
	-- non-boss mobs at the floor or better.
	local function scan(id)
		local it = IDB.Get(id)
		if not (it and BP.INV_GROUP[it.inv] and BP.Usable(it, classFile, math.max(60, it.req or 0))) then return end
		local ok, rec = pcall(C.Item, id)
		for _, src in ipairs(ok and rec and rec.sources or {}) do
			if src.type == "drop" and src.instance and src.npc and (src.chance or 0) >= min then
				if isBoss[src.npc] == nil then
					local okN, n = pcall(C.Npc, src.npc)
					isBoss[src.npc] = (okN and n and n.boss) and true or { name = okN and n and n.name or nil }
				end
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
		trash, building = idx, false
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
		for _, id in ipairs(b.items or {}) do bossItem[id] = true end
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
function J.Drop(id, npc)
	local key = level() .. ":" .. tostring(BP.LastPlan) .. ":" .. tostring(BP.Settings().minUpgrade)
	if key ~= cacheKey then cache, cacheKey = {}, key end
	local ck = id .. ":" .. tostring(npc)
	if cache[ck] then return cache[ck] end
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(id)
	local group = it and BP.INV_GROUP[it.inv]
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

-- The drops shown: "all", "you" (gear for your spec), or "up" (upgrades
-- and your plan's picks). state.all and state.up follow it.
function J.Show() return state.up and "up" or (state.all and "all" or "you") end
function J.SetShow(v)
	state.all, state.up = (v == "all"), (v == "up")
	BP.Settings().journalShow = (v ~= "you") and v or nil
end
function J.Shows(d)
	if state.up then
		if d.fit == "up" then return true end
		if not (BP.Moments and BP.Moments.PlanRank) then return false end
		local _, picked = BP.Moments.PlanRank(d.id)
		return picked and true or false
	end
	return state.all or d.fit ~= "no"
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
-- brings all its drops; so does a boss.
function J.Search(q)
	q = q and q:lower()
	local out = {}
	if not q or q == "" then return out end
	for _, kind in ipairs({ "dungeon", "raid" }) do
		for _, e in ipairs(J.Instances(kind)) do
			local placeHit = tostring(e.rec.name):lower():find(q, 1, true) ~= nil
			local groups = {}
			for _, b in ipairs(e.rec.bosses or {}) do groups[#groups + 1] = b end
			local t = J.Trash(e.rec)
			if t then groups[#groups + 1] = t end
			for _, b in ipairs(groups) do
				local bossHit = placeHit or tostring(b.name):lower():find(q, 1, true) ~= nil
				for _, id in ipairs(b.items or {}) do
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
		elseif d.fit == "spec" then
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  For your spec, but no gain over what you wear.", 0.7, 0.7, 0.7, true)
		else
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  Not for you: your class doesn't wear it, or your spec doesn't value it.", 0.7, 0.7, 0.7, true)
		end
		GameTooltip:AddLine("From " .. tostring(self.boss and self.boss.name or "a boss")
			.. (d.chance and string.format(", %.0f%% chance", d.chance) or ""), 0.7, 0.7, 0.7, true)
		if BP.Tracker and BP.Tracker.RankLine then BP.Tracker.RankLine(self.rank, self.picked) end
		GameTooltip:AddLine("Click: open it here  ·  Shift-click: link it in chat", 0.6, 0.6, 0.6, true)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self)
		if IsShiftKeyDown and IsShiftKeyDown() then
			local link = GetItemInfo and select(2, GetItemInfo(self.d.id))
			if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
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
	local tag = (rank == 1 and "BiS") or (rank == 2 and "2nd") or (picked and "Pick") or nil
	r.name:SetText(itemName(d.id) .. (tag and ("  " .. K.colored((picked or rank == 1) and "accent" or "textDim", tag)) or ""))
	r.rank, r.picked = rank, picked
	if d.fit == "no" then r.name:SetTextColor(BP.Color("textMuted")) else r.name:SetTextColor(legible(K.itemColor(d.id))) end
	local lv = level()
	r.sub:SetText((d.slot or "Not gear") .. ((d.req and d.req > lv) and ("  ·  level " .. d.req) or ""))
	if d.fit == "up" then
		r.fit:SetText(BP.GainText({ gainPct = d.up.pct, newSlot = d.up.pct == nil, value = d.up.points })
			.. (d.up.atLevel and ("  at " .. d.up.atLevel) or ""))
		r.fit:SetTextColor(BP.Color("success"))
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
	J.SetShow(BP.Settings().journalShow or "you")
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
		if q ~= state.query then state.query = q; J.Render() end
	end)
	box:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	ui.search = box

	ui.kinds = {}
	local prev
	for _, k in ipairs({ { "dungeon", "Dungeons" }, { "raid", "Raids" }, { "sets", "Sets" } }) do
		local b = segment(left, k[2], function()
			state.kind, state.sel, state.open = k[1], nil, nil
			J.Render()
		end)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 2, 0) else b:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -10) end
		b.key = k[1]
		ui.kinds[#ui.kinds + 1] = b
		prev = b
	end

	local lscroll = K.scrollArea(left)
	lscroll:SetPoint("TOPLEFT", 0, -INSET - 30 - 10 - 24 - 10)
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
	ui.title:SetPoint("RIGHT", -250, 0)
	ui.sub = K.text(right, "small", "textDim")
	ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
	ui.sub:SetPoint("RIGHT", -250, 0)
	ui.shows = {}
	prev = nil
	-- What a place's drops show: every one, gear for you, or only upgrades
	-- (and your plan's picks). Kept between sessions.
	for _, k in ipairs({ { "all", "All drops" }, { "you", "For you" }, { "up", "Upgrades" } }) do
		local b = segment(right, k[2], function() J.SetShow(k[1]); J.Render() end)
		if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0) else b:SetPoint("TOPRIGHT", -INSET, -INSET) end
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
	ui.drops = pool(rscroll.child, makeDrop)
	ui.empty = K.text(rscroll.child, "note", "textMuted", "CENTER")
	ui.empty:SetWordWrap(true)
	ui.empty:SetPoint("TOPLEFT", INSET, -24); ui.empty:SetPoint("RIGHT", rscroll.child, "RIGHT", -INSET, 0)
end

-- The chosen place: the one you're in, else the one picked, else the first
-- of the list (for your level).
local function chosen(list)
	local here = BP.Moments and BP.Moments.Instance and BP.Moments.Instance()
	if not state.sel and here and ((here.kind == "raid") == (state.kind == "raid")) then state.sel = here.key end
	for _, e in ipairs(list) do if e.rec.key == state.sel then return e end end
	state.sel = list[1] and list[1].rec.key or nil
	return list[1]
end

local function drawList(list, sel)
	ui.places:Reset(); ui.groups:Reset()
	local y, lastYours = 4, nil
	local body = ui.lscroll.child
	for _, e in ipairs(list) do
		if e.yours ~= lastYours then
			local g = ui.groups:Next()
			g:SetText(e.yours and "For your level" or (lastYours == nil and "All" or "Other levels"))
			g:ClearAllPoints(); g:SetPoint("TOPLEFT", INSET, -y - 6)
			y = y + 26
			lastYours = e.yours
		end
		local r = ui.places:Next()
		r.key = e.rec.key
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
		local on = sel and e.rec.key == sel.rec.key
		r.sel:SetShown(on); r.bar:SetShown(on)
		r.name:SetText(e.rec.name)
		r.name:SetTextColor(BP.Color(on and "text" or "textDim"))
		r.range:SetText(J.Range(e))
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
			local link = o and GetItemInfo and select(2, GetItemInfo(o.d.id))
			if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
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
		p.fit:SetText("An upgrade: " .. BP.GainText({ gainPct = d.up.pct, newSlot = d.up.pct == nil, value = d.up.points })
			.. " " .. (d.slot or "") .. (d.up.atLevel and (", once you're level " .. d.up.atLevel) or "") .. ".")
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

local function drawBoss(boss, label, y)
	local h = ui.heads:Next()
	local drops, ups = {}, 0
	for _, id in ipairs(boss.items or {}) do
		local d = J.Drop(id, boss.npcOf and boss.npcOf[id] or boss.npc)
		if d.fit == "up" then ups = ups + 1 end
		if J.Shows(d) then drops[#drops + 1] = d end
	end
	table.sort(drops, function(a, b)
		local ra, rb = (a.fit == "up" and 0) or (a.fit == "spec" and 1) or 2, (b.fit == "up" and 0) or (b.fit == "spec" and 1) or 2
		if ra ~= rb then return ra < rb end
		if a.fit == "up" and (a.up.pct or 1e9) ~= (b.up.pct or 1e9) then return (a.up.pct or 1e9) > (b.up.pct or 1e9) end
		return a.id < b.id
	end)
	-- Upgrades only: a boss with none isn't shown at all.
	if state.up and #drops == 0 then h:Hide() return y, ups end
	h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", ui.rscroll.child, "RIGHT", 0, 0)
	h.glyph:SetTexture(K.MEDIA .. (boss.trash and "icon-collect" or "icon-kill"))
	h.glyph:SetVertexColor(BP.Color("textDim"))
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
	return y + 10, ups
end

-- The upgrade path of a Tier 0.5 set (Sets.Path): an intro, then a card a
-- stage: the Dungeon Set 1 pieces it takes -> the Tier 0.5 pieces it gives,
-- its status and Guide me, and a checklist (the side chain before it, each
-- piece and material to bring with your count, the turn-in).
local ICON, LINE_H, PAIR_H, CARD_X = 28, 18, 40, 40 -- a pair row; the card's text edge (after the timeline gutter)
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
		state.kind, state.query, state.open = "dungeon", itemName(self.id), nil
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
	c.rule = K.tex(c.card, "ARTWORK", "text"); c.rule:SetHeight(1); c.rule:SetAlpha(0.07)
	c.pairs, c.lines = {}, {}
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

local function stageLine(c, i)
	local l = c.lines[i]
	if not l then
		l = CreateFrame("Frame", nil, c.card)
		l:SetHeight(LINE_H)
		l.glyph = l:CreateTexture(nil, "ARTWORK")
		l.glyph:SetSize(12, 12); l.glyph:SetPoint("LEFT", 0, 0)
		l.text = K.text(l, "small", "textDim")
		l.text:SetPoint("LEFT", 20, 0)
		l.count = K.text(l, "number", "textMuted", "RIGHT")
		l.count:SetPoint("RIGHT", 0, 0)
		l.text:SetPoint("RIGHT", l.count, "LEFT", -8, 0)
		l.text:SetWordWrap(false)
		c.lines[i] = l
	end
	return l
end

local STATUS = { done = { "Done", "success" }, now = { "Next", "accent" }, later = { "Later", "textMuted" } }

-- Draws the path at y; returns the new y.
function J.DrawPath(path, y)
	local body = ui.rscroll.child
	local p = ui.pathIntro
	if not p then
		p = CreateFrame("Frame", nil, body)
		p.head = K.text(p, "label", "text")
		p.head:SetPoint("TOPLEFT", 0, 0)
		p.count = K.text(p, "small", "textMuted", "RIGHT")
		p.count:SetPoint("TOPRIGHT", 0, 0)
		p.text = K.text(p, "note", "textDim")
		p.text:SetWordWrap(true)
		p.segs = {}
		ui.pathIntro = p
		ui.stages = pool(body, makeStage)
	end
	local w = math.max(300, (ui.rscroll:GetWidth() or 0) - 2 * INSET)
	p:ClearAllPoints(); p:SetPoint("TOPLEFT", INSET, -y); p:SetWidth(w)
	p.head:SetText("How Tier 0.5 works")
	p.count:SetText(path.done .. " of " .. #path.stages .. " stages done")
	-- The progress strip: a segment a stage.
	local n = #path.stages
	local segW = (w - (n - 1) * 4) / n
	for i, st in ipairs(path.stages) do
		local seg = p.segs[i]
		if not seg then seg = p:CreateTexture(nil, "ARTWORK"); p.segs[i] = seg end
		seg:ClearAllPoints(); seg:SetSize(segW, 4)
		seg:SetPoint("TOPLEFT", (i - 1) * (segW + 4), -22)
		local col = st.state == "done" and "success" or st.state == "now" and "accent" or "text"
		local r, g, b = BP.Color(col)
		seg:SetColorTexture(r, g, b, st.state == "later" and 0.12 or 0.9)
		seg:Show()
	end
	for i = n + 1, #p.segs do p.segs[i]:Hide() end
	p.text:ClearAllPoints(); p.text:SetPoint("TOPLEFT", 0, -36); p.text:SetWidth(w)
	p.text:SetText("You don't loot Tier 0.5. You trade your Dungeon Set 1 pieces for it, a few at a time, from level 58: "
		.. "each stage below turns the pieces on the left into the ones on the right, after a short side chain. "
		.. "The pieces you hand in are used up. Guide me walks a stage step by step.")
	local ph = 36 + p.text:GetStringHeight()
	p:SetHeight(ph); p:Show()
	y = y + ph + 16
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
		local chain = st.chain and st.chain.total > 0 and ("side chain " .. st.chain.done .. "/" .. st.chain.total) or nil
		c.where:SetText(table.concat({ st.npc or "", st.zone or "", chain or "" }, "  ·  "):gsub("^[%s·]+", ""):gsub("[%s·]+$", ""))
		local sr, sg, sb = BP.Color(stat[2])
		c.status.bg:SetColorTexture(sr, sg, sb, 0.16)
		c.status.label:SetText(stat[1]); c.status.label:SetTextColor(sr, sg, sb)
		c.status:SetWidth(c.status.label:GetStringWidth() + 16)
		c.edge:SetShown(st.state == "now")
		c.guide.quest = st.quest
		c.guide:SetShown(st.state ~= "done")
		c.card:SetAlpha(st.state == "later" and 0.8 or 1)
		-- X turns into Y: a row a slot, its Dungeon Set 1 piece -> its Tier 0.5 piece.
		local fromOf = {}
		for _, id in ipairs(st.from) do
			local it = Polestar and Polestar.ItemDB and Polestar.ItemDB.Get and Polestar.ItemDB.Get(id)
			local g = it and BP.INV_GROUP[it.inv]
			if g then fromOf[g] = id end
		end
		local py = 46
		for _, r in ipairs(c.pairs) do r:Hide() end
		for i, to in ipairs(st.to) do
			local it = Polestar and Polestar.ItemDB and Polestar.ItemDB.Get and Polestar.ItemDB.Get(to)
			local g = it and BP.INV_GROUP[it.inv]
			local from = g and fromOf[g]
			local r = pairRow(c, i)
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 14, -py); r:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
			if from then
				local have = Sets_Have and Sets_Have(from)
				fillSide(r.from, from, have and "Dungeon Set 1  ·  yours" or "Dungeon Set 1", have)
			else
				r.from:Hide()
			end
			local got = Sets_Have and Sets_Have(to)
			fillSide(r.to, to, (BP.GROUP_LABEL and BP.GROUP_LABEL[g] or g or "") .. (got and "  ·  yours" or ""), got)
			r.arrow:SetShown(from ~= nil)
			r:Show()
			py = py + PAIR_H
		end
		-- The checklist: the side chain, the materials (your count), the turn-in.
		c.rule:ClearAllPoints(); c.rule:SetPoint("TOPLEFT", 14, -(py + 2)); c.rule:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
		local items = {}
		if st.chain and st.chain.total > 0 then
			local lead = st.chain.done >= st.chain.total
			items[#items + 1] = { lead or st.state == "done", "Side chain" .. ((not lead and st.chain.step) and ("  ·  next: " .. st.chain.step) or ""), st.chain.done .. "/" .. st.chain.total }
		end
		for _, m in ipairs(st.mats) do
			items[#items + 1] = { m.have >= m.count, itemName(m.id), math.min(m.have, m.count) .. "/" .. m.count }
		end
		for _, id in ipairs(st.from) do
			local have = Sets_Have and Sets_Have(id)
			items[#items + 1] = { have, "Bring " .. itemName(id), have and "1/1" or "0/1" }
		end
		items[#items + 1] = { st.state == "done", "Turn in to " .. (st.npc or "the quest giver") .. (st.zone and (", " .. st.zone) or ""), "" }
		local ly = py + 10
		for _, l in ipairs(c.lines) do l:Hide() end
		for i, it in ipairs(items) do
			local l = stageLine(c, i)
			l:ClearAllPoints(); l:SetPoint("TOPLEFT", 14, -ly); l:SetPoint("RIGHT", c.card, "RIGHT", -14, 0)
			l.glyph:SetTexture(K.MEDIA .. (it[1] and "check" or "ring"))
			l.glyph:SetVertexColor(BP.Color(it[1] and "success" or "textMuted"))
			l.text:SetText(it[2])
			l.text:SetTextColor(BP.Color(it[1] and "textMuted" or "textDim"))
			l.count:SetText(it[3])
			l.count:SetTextColor(BP.Color(it[1] and "success" or "textMuted"))
			l:Show()
			ly = ly + LINE_H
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
	ui.places:Reset(); ui.groups:Reset(); ui.heads:Reset(); ui.drops:Reset(); ui.empty:Hide()
	ui.shownSet = nil
	ui.pinAll:Hide()
	if ui.pathIntro then ui.pathIntro:Hide(); ui.stages:Reset() end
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
	for _, set in ipairs(Sets.List()) do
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
		if set.kind ~= lastKind then
			local g = ui.groups:Next()
			g:SetText(set.kind == "raid" and "Raid sets" or "Dungeon sets")
			g:ClearAllPoints(); g:SetPoint("TOPLEFT", INSET, -y - 6)
			y = y + 26
			lastKind = set.kind
		end
		local r = ui.places:Next()
		r.key = set.id
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", lbody, "RIGHT", 0, 0)
		local on = sel and set.id == sel.id
		r.sel:SetShown(on); r.bar:SetShown(on)
		r.name:SetText(set.name)
		r.name:SetTextColor(BP.Color(on and "text" or "textDim"))
		r.range:SetText(set.have .. "/" .. #set.items)
		y = y + 28
	end
	lbody:SetHeight(math.max(1, y + 8))
	ui.lscroll:UpdateThumb()
	y = 8
	if not sel then
		ui.title:SetText("Sets")
		ui.sub:SetText("")
		ui.empty:SetText(q and "No set or piece matches." or "No dungeon or raid set you wear drops in Polestar's loot lists.")
		ui.empty:Show(); y = 80
	else
		ui.shownSet = sel
		ui.pinAll:Show()
		ui.title:SetText(sel.name)
		local isChain = false
		for _, src in pairs(sel.src) do if src.quest then isChain = true end end
		local lv = isChain and "from level 58" or ((sel.req == sel.hi) and ("level " .. sel.req) or ("levels " .. sel.req .. "–" .. sel.hi))
		ui.sub:SetText((isChain and "Tier 0.5 set" or sel.kind == "raid" and "Raid set" or "Dungeon set") .. "  ·  " .. lv
			.. "  ·  " .. sel.have .. " of " .. #sel.items .. " yours"
			.. (sel.pinned > 0 and ("  ·  " .. BP.UIKit.colored("accent", sel.pinned .. " pinned")) or ""))
		-- A Tier 0.5 set: how it's made first, stage by stage.
		local path = Sets.Path and Sets.Path(sel)
		ui.pinAll.label:SetText(path and "Plan the upgrade" or "Pin missing pieces")
		ui.pinAll:SetWidth(ui.pinAll.label:GetStringWidth() + 32)
		if path then y = J.DrawPath(path, y) end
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
	if not (page and page:IsShown()) then return end
	if ui.detail then ui.detail:Hide() end
	for _, b in ipairs(ui.kinds) do b:SetOn(b.key == state.kind) end
	for _, b in ipairs(ui.shows) do b:SetOn(b.key == J.Show()); b:SetShown(state.kind ~= "sets") end
	if state.kind == "sets" then
		ui.search.hint:SetText("Sets and pieces")
		return renderSets(keepScroll)
	end
	ui.search.hint:SetText("Items, bosses, places")
	ui.pinAll:Hide()
	local list = J.Instances(state.kind)
	local sel = chosen(list)
	drawList(list, state.query and nil or sel)
	ui.heads:Reset(); ui.drops:Reset(); ui.empty:Hide()
	local body = ui.rscroll.child
	local y = 8
	if state.query then
		if not J.TrashReady() then J.BuildTrash(function() J.Render() end) end
		local hits = J.Search(state.query)
		ui.title:SetText('"' .. state.query .. '"')
		ui.sub:SetText(#hits == 0 and "No drops match." or (#hits .. (#hits >= MAX_HITS and "+ drops" or (#hits == 1 and " drop" or " drops"))
			.. ((J.Show() == "up" and " that are upgrades") or (state.all and "") or " for you") .. ", across every dungeon and raid"))
		-- Hits grouped under "Place · Boss".
		local i = 1
		while i <= #hits do
			local hit = hits[i]
			local boss = { name = hit.boss.name, npc = hit.boss.npc, items = {} }
			boss.trash, boss.npcOf, boss.mobOf = hit.boss.trash, hit.boss.npcOf, hit.boss.mobOf
			while i <= #hits and hits[i].boss == hit.boss do boss.items[#boss.items + 1] = hits[i].d.id; i = i + 1 end
			y = drawBoss(boss, hit.inst.rec.name .. "  ·  " .. hit.boss.name, y)
		end
	elseif sel then
		local total = 0
		for _, b in ipairs(sel.rec.bosses or {}) do
			local u
			y, u = drawBoss(b, b.name, y)
			total = total + u
		end
		-- Then the trash, once the mobs are read (the first time, a moment).
		if J.TrashReady() then
			local t = J.Trash(sel.rec)
			if t then
				local u
				y, u = drawBoss(t, "Trash", y)
				total = total + u
			end
		else
			J.BuildTrash(function() J.Render() end)
		end
		ui.title:SetText(sel.rec.name)
		ui.sub:SetText(J.Range(sel) .. ((sel.lo and sel.hi) and " levels" or "")
			.. ((sel.entry and sel.entry < (sel.lo or 0)) and ("  ·  enter from " .. sel.entry) or "")
			.. "  ·  " .. #(sel.rec.bosses or {}) .. " bosses"
			.. (total > 0 and ("  ·  " .. BP.UIKit.colored("success", total .. (total == 1 and " upgrade" or " upgrades") .. " for you")) or ""))
		if state.up and y <= 8 and #(sel.rec.bosses or {}) > 0 then
			ui.empty:SetText("Nothing that drops in " .. sel.rec.name .. " is an upgrade for you. For you or All drops shows the rest."); ui.empty:Show(); y = 80
		end
		if #(sel.rec.bosses or {}) == 0 then
			ui.empty:SetText("Polestar has no loot list for " .. sel.rec.name .. "."); ui.empty:Show(); y = 80
		end
	else
		ui.title:SetText("Dungeons")
		ui.sub:SetText("")
		ui.empty:SetText("Polestar's Codex isn't loaded: its dungeons and their drops come from it."); ui.empty:Show(); y = 80
	end
	body:SetHeight(math.max(1, y))
	if not keepScroll then ui.rscroll:SetVerticalScroll(0) end
	ui.rscroll:UpdateThumb()
end
