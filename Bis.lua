-- BiS Path's Gear tab: your slots laid out as the character panel lays them
-- out, no model: the left column's slots down the left, the right column's
-- down the right, the weapons under the middle. Next to each slot, toward
-- the middle, what you wear; then your plan's pick for it, and the slot's
-- best when that's another item. A slot you've done (you wear its best, or
-- the plan's pick) is framed in gold; one where you hold a lower-rank
-- piece and only its upgrade quest is left, in blue. The middle: your character wearing
-- the plan's picks, and under it the chosen slot's pick and best in words
-- (where each comes from, its share of the best); the weapons along the
-- bottom. Every item for a slot, by source, is Forever Leveling BiS's page:
-- "Open FLBiS" opens it.
local _, ns = ...
local BP = ns.BP

local V = {}
BP.BisView = V

local K
local page, ui
local state = { slot = nil }
V.state = state -- for tests

local ICON, GAP, INSET = 34, 6, 16
local ROW_H = 50 -- set to fit the page in V.Render (50 to 64)
local FAN_W = 3 * (ICON + GAP) -- a side's worn item, its pick and its best
local TEXT_H = 46 + 2 * 34 -- the middle's words, under your character
local MID_MAX = 520 -- the middle's widest: on a wide window the columns move in to it
local LEFT = { "head", "neck", "shoulder", "back", "chest", "wrist" }
local RIGHT = { "hands", "waist", "legs", "feet", "finger1", "finger2", "trinket1", "trinket2" }
local BOTTOM = { "mainhand", "offhand", "ranged" }
local RANK_LABEL = { "BiS", "2nd", "3rd", "4th", "5th" }
-- Scores this close count as a tie: the badge shows the shared rank ("2="),
-- so a few tenths of a point don't read as 2nd against 5th.
local TIE = 0.03

-- Each listed item's shown rank: the first of a run of items within TIE of
-- the run's first. -> { [i] = rank }, { [i] = true when it shares it }.
local function tieRanks(scores, n)
	local rank, tied = {}, {}
	local head, headScore = 1, scores[1]
	for i = 1, n do
		local sc = scores[i]
		if i > 1 and not (sc and headScore and headScore > 0 and sc >= headScore * (1 - TIE)) then head, headScore = i, sc end
		rank[i] = head
	end
	for i = 1, n do
		if (rank[i - 1] == rank[i]) or (rank[i + 1] == rank[i]) then tied[i] = true end
	end
	return rank, tied
end
BP._tieRanks = tieRanks

local function slotDef(key)
	for _, sl in ipairs(BP.SLOTS) do if sl.key == key then return sl end end
end

-- A slot's name: the ranged slot is a relic for paladins, druids and shamans.
local RELIC = { PALADIN = true, DRUID = true, SHAMAN = true }
local function slotLabel(key)
	if key == "ranged" then
		local classFile = select(2, UnitClass("player"))
		if RELIC[classFile] then return "Relic" end
	end
	return (slotDef(key) or {}).label or key
end
-- Rings and trinkets come in pairs: what the other one wears.
local PAIR = { finger1 = "finger2", finger2 = "finger1", trinket1 = "trinket2", trinket2 = "trinket1" }

local function isRaidGear(id)
	local F = BP.Forever
	return id ~= nil and ((F and F.RAID_ITEMS and F.RAID_ITEMS[id]) or (BP.RaidOnly and BP.RaidOnly(id))) or false
end

local function entryFor(plan, key)
	for _, e in ipairs(plan and plan.slots or {}) do
		if (e.slot and e.slot.key or e.slot) == key then return e end
	end
end

-- A slot's list and scores. The second ring or trinket leaves out the first's
-- BiS: you'd wear that one already, and most are unique.
local SECOND = { finger2 = "finger1", trinket2 = "trinket1" }
local function listFor(plan, key)
	local e = entryFor(plan, key)
	local top, scores = e and e.top or {}, e and e.topScore or {}
	local firstOf = SECOND[key] and entryFor(plan, SECOND[key])
	local skip = firstOf and firstOf.top and firstOf.top[1]
	if not skip then return top, scores, e end
	local t, sc = {}, {}
	for i, id in ipairs(top) do
		if id ~= skip then t[#t + 1] = id; sc[#sc + 1] = scores[i] end
	end
	return t, sc, e
end

-- What "you wear" means here: your plan's spec's gear set when it isn't on
-- (V.Render sets it), else your gear.
local wornFrom
local function worn(key)
	local sl = slotDef(key)
	if not sl then return nil end
	if wornFrom and wornFrom[sl.inv] then return wornFrom[sl.inv] end
	return GetInventoryItemID and GetInventoryItemID("player", sl.inv) or nil
end

-- A finished slot's frame: gold when you wear the best (or the plan's pick),
-- blue when you hold a lower-rank piece in your bags or bank and only its
-- upgrade quest is left.
local DONE_GOLD = { 1, 0.82, 0 }
local DONE_BLUE = { 0.25, 0.6, 1 }
local HELD_TIP = "Lower rank item in inventory or bank"

-- The line for a pick whose base is yours: what's left is the quest.
local function baseText(base, missing)
	local t = "You have " .. K.itemName(base) .. ": no drop left, only the quest that upgrades it"
	if missing and #missing > 0 then
		local names = {}
		for _, id in ipairs(missing) do names[#names + 1] = K.itemName(id) end
		t = t .. " (it also takes " .. table.concat(names, ", ") .. ", which you don't have yet)"
	end
	return t .. "."
end

-- A slot as the tab shows it: what you wear, the plan's pick, the slot's
-- best, and whether it's done (you wear the best or the pick).
local function slotView(plan, key)
	local e = entryFor(plan, key)
	local top, scores = listFor(plan, key)
	local shownRank, tied = tieRanks(scores, #top)
	local w = worn(key)
	local v = { e = e, top = top, scores = scores, shownRank = shownRank, tied = tied, worn = w,
		pick = e and e.pick and e.pick.id or nil, best = top[1] }
	for i, id in ipairs(top) do
		if id == w then v.wornRank = i end
		if id == v.pick then v.pickRank = i end
	end
	-- `have`: the plan found nothing better than what you wear, set bonuses
	-- counted (the Virtuous Mitts with their set, over a better-scoring
	-- Hands of the Exalted Herald alone).
	v.beats = w ~= nil and e ~= nil and e.have and v.pick ~= w or false
	v.done = w ~= nil and ((v.wornRank and shownRank[v.wornRank] == 1) or v.pick == w or v.beats) or false
	-- Done but for an upgrade: the pick's base is yours (the Devout Crown, for
	-- the Virtuous Crown), so no drop is left, only its quest. `baseMissing`:
	-- the quest's other pieces you don't have (the Robe goes in with the Crown).
	local M = BP.Moments
	if not v.done and v.pick and M and M.BaseInHand and not (BP.Sets and BP.Sets.Have(v.pick)) then
		v.base, v.baseMissing = M.BaseInHand(v.pick)
	end
	v.finished = v.done or v.base ~= nil
	return v
end
V._slotView = slotView -- for tests

-- Where an item comes from, in a few words: its first sources' kind and place.
local KIND_WORD = { drop = "Drop", quest = "Quest", vendor = "Vendor", craft = "Crafted", rep = "Reputation", pvp = "PvP", object = "Found", gift = "Gift" }
-- Quests first, containers last: the Virtuous Crown is Saving the Best for
-- Last's reward, not the bag that also holds it.
local ORDER = { quest = 0, container = 2 }
local function whereText(id, n)
	local rows = {}
	for i, row in ipairs(BP.ItemSources and BP.ItemSources(id, true) or {}) do rows[#rows + 1] = { row = row, i = i } end
	table.sort(rows, function(a, b)
		local oa, ob = ORDER[a.row.type] or 1, ORDER[b.row.type] or 1
		if oa ~= ob then return oa < ob end
		return a.i < b.i
	end)
	local out = {}
	for _, it in ipairs(rows) do
		local row = it.row
		if #out >= (n or 2) then break end
		local bits = { KIND_WORD[row.type] or row.type or "?" }
		if row.label then bits[#bits + 1] = row.label end
		if row.zone and row.zone ~= row.label then bits[#bits + 1] = row.zone end
		if row.chance and row.chance > 0 and row.type == "drop" then bits[#bits + 1] = string.format("%.0f%%", row.chance) end
		out[#out + 1] = table.concat(bits, " · ")
	end
	return out
end

-- Forever Leveling BiS's window: every item for every slot, by source. Its
-- only way in is its slash command, which opens or closes it.
local function openFLBiS()
	local f = SlashCmdList and SlashCmdList.FOREVERLEVELINGBIS
	if f and pcall(f, "") then return true end
	BP.Print("Forever Leveling BiS isn't loaded.")
	return false
end
V.OpenFLBiS = openFLBiS

-- An item button: its icon in a quality frame, a rank badge in the corner,
-- a tick when it's yours. role: "pick", "best", or nil for what you wear.
-- An enchant's words for the tooltip and the middle: { { text, r, g, b } }.
local VIOLET = { 0.72, 0.5, 1 }
V.VIOLET = VIOLET
function V.EnchantLines(v)
	local out = {}
	if not v then return out end
	local G = { BP.Color("success") }
	local M = { 0.7, 0.7, 0.7 }
	if v.enchanted then
		out[#out + 1] = { "Enchanted" .. (v.text and (": " .. v.text) or ""), G[1], G[2], G[3] }
		if v.best then out[#out + 1] = { "Best for you: " .. v.best.what .. (v.best.price and ("  ·  " .. BP.Money(v.best.price) .. " at the AH") or ""), M[1], M[2], M[3] } end
	elseif v.best then
		out[#out + 1] = { "No enchant. Best for you: " .. v.best.what, VIOLET[1], VIOLET[2], VIOLET[3] }
		out[#out + 1] = { (v.best.price and ("The scroll: " .. BP.Money(v.best.price) .. " at the Auction House, or ") or "The scroll from the Auction House, or ") .. "an enchanter", M[1], M[2], M[3] }
	end
	return out
end

local function makeIcon(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(ICON, ICON)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1); b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.empty = K.tex(b, "BACKGROUND", "panelAlt"); b.empty:SetAllPoints()
	-- The rank, as the game prints a stack's count: bottom right, outlined.
	b.badge = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	b.badge:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
	b.tick = b:CreateTexture(nil, "OVERLAY")
	b.tick:SetTexture(K.MEDIA .. "check"); b.tick:SetSize(12, 12)
	b.tick:SetPoint("TOPRIGHT", 3, 3)
	b.tick:SetVertexColor(BP.Color("success"))
	-- Raid gear: the raid skull in the top left corner.
	b.raidMark = b:CreateTexture(nil, "OVERLAY")
	b.raidMark:SetTexture(K.MEDIA .. "icon-elite"); b.raidMark:SetSize(12, 12)
	b.raidMark:SetPoint("TOPLEFT", -3, 3)
	b.raidMark:SetVertexColor(BP.Color("danger"))
	-- The enchant, on what you wear: violet, an enchant to get; green, enchanted.
	b.ench = b:CreateTexture(nil, "OVERLAY")
	b.ench:SetTexture(K.MEDIA .. "sparkle"); b.ench:SetSize(13, 13)
	b.ench:SetPoint("BOTTOMLEFT", -3, -3)
	b.ench:Hide()
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnEnter", function(self)
		if not self.item then
			if self.slotKey then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(slotLabel(self.slotKey))
				GameTooltip:AddLine("Nothing worn.", 0.7, 0.7, 0.7)
				if self.held then GameTooltip:AddLine(HELD_TIP, DONE_BLUE[1], DONE_BLUE[2], DONE_BLUE[3]) end
				GameTooltip:Show()
			end
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.item)
		GameTooltip:AddLine(" ")
		local label = slotLabel(self.slotKey)
		local rank = self.shown and ((self.tied and "joint " or "") .. RANK_LABEL[self.shown]) or nil
		if self.role == "pick" then
			GameTooltip:AddLine("BiS Path: your plan's pick for " .. label
				.. (rank and ("  ·  " .. rank) or "")
				.. (self.pct and self.shown ~= 1 and string.format("  ·  %d%% of the best", math.floor(self.pct * 100 + 0.5)) or ""), BP.Color("accent"))
			if self.base then GameTooltip:AddLine(baseText(self.base, self.baseMissing), BP.Color("success")) end
		elseif self.role == "best" then
			GameTooltip:AddLine("BiS Path: the best for " .. label .. " by your spec's score", BP.Color("accent"))
			if self.why then local wr, wg, wb = BP.Color("warning"); GameTooltip:AddLine("Not your pick: " .. self.why, wr, wg, wb, true) end
		else
			GameTooltip:AddLine("BiS Path: you wear this" .. (self.done and "  ·  done" or (rank and ("  ·  your " .. rank)) or "  ·  not on the list"), BP.Color("accent"))
		end
		if self.held and not self.role then GameTooltip:AddLine(HELD_TIP, DONE_BLUE[1], DONE_BLUE[2], DONE_BLUE[3]) end
		if not self.role and self.enchant then
			for _, l in ipairs(V.EnchantLines(self.enchant)) do GameTooltip:AddLine(l[1], l[2], l[3], l[4], true) end
		end
		if self.other then GameTooltip:AddLine("You wear it in your other " .. (self.slotKey:find("finger") and "ring" or "trinket") .. " slot", BP.Color("success"))
		elseif self.yours and self.role then GameTooltip:AddLine("You have it", BP.Color("success")) end
		if self.raid then GameTooltip:AddLine("Raid gear", BP.Color("danger")) end
		local note = self.role and BP.UnscoredNote and BP.UnscoredNote(self.item)
		if note then local wr, wg, wb = BP.Color("warning"); GameTooltip:AddLine(note, wr, wg, wb, true) end
		for _, w in ipairs(whereText(self.item, 2)) do GameTooltip:AddLine(w, 0.8, 0.8, 0.8, true) end
		GameTooltip:AddLine(self.role and "Click: show the slot.  Right-click: pin it to the slot." or "Click: show the slot.  Right-click: swap to another item.", 0.5, 0.5, 0.5, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self, button)
		if self.item and IsModifiedClick and IsModifiedClick("CHATLINK") then
			BP.LinkInChat(self.item)
			return
		end
		-- Right-click what you wear (or an empty slot): every item for the slot.
		if button == "RightButton" and not self.role and self.slotKey then
			V.ShowSwap(self.slotKey)
			return
		end
		if button == "RightButton" and self.role and self.item and self.slotKey then
			BP.Settings().pins[self.slotKey] = self.item
			BP.Settings().skips[self.item] = nil
			BP.Print("Pinned " .. K.itemName(self.item) .. " to " .. (slotLabel(self.slotKey)) .. ". Optimizing your plan around it.")
			if BP.RunOptimize then BP.RunOptimize() end
			return
		end
		state.slot = self.slotKey
		V.Render()
	end)
	return b
end

-- The frame of a finished slot: 3 px, outside the icon's own 1 px edge so
-- it reads at a glance. Gold when you wear the best; blue when you hold the
-- piece and only its upgrade quest is left.
local DONE_W = 3
local function doneFrame(b, on, c)
	if not b.doneEdge then
		if not on then return end
		b.doneEdge = {}
		for i = 1, 4 do
			local t = b:CreateTexture(nil, "OVERLAY", nil, 7)
			b.doneEdge[i] = t
		end
		local e, w = b.doneEdge, DONE_W
		e[1]:SetPoint("TOPLEFT", -w, w); e[1]:SetPoint("TOPRIGHT", w, w); e[1]:SetHeight(w)
		e[2]:SetPoint("BOTTOMLEFT", -w, -w); e[2]:SetPoint("BOTTOMRIGHT", w, -w); e[2]:SetHeight(w)
		e[3]:SetPoint("TOPLEFT", -w, 0); e[3]:SetPoint("BOTTOMLEFT", -w, 0); e[3]:SetWidth(w)
		e[4]:SetPoint("TOPRIGHT", w, 0); e[4]:SetPoint("BOTTOMRIGHT", w, 0); e[4]:SetWidth(w)
	end
	c = c or DONE_GOLD
	for _, t in ipairs(b.doneEdge) do t:SetColorTexture(c[1], c[2], c[3], 1); t:SetShown(on) end
end

local function fill(b, id, role, opts)
	b.item, b.role = id, role
	b.pct, b.yours, b.other, b.done = opts.pct, opts.yours, opts.other, opts.done
	b.shown, b.tied, b.why = opts.shown, opts.tied, opts.why
	b.base, b.baseMissing = opts.base, opts.baseMissing
	b.held = opts.held
	b.empty:SetShown(not id)
	if id then
		b.icon:SetTexture(K.itemIcon(id)); b.icon:Show()
		local r, g, bl = K.itemColor(id)
		BP.Border(b, r, g, bl, opts.dim and 0.4 or 0.85)
	else
		b.icon:Hide()
		BP.Border(b, 1, 1, 1, 0.08)
	end
	b.icon:SetDesaturated(opts.dim and not opts.yours or false)
	local badge = (id and opts.shown) and (tostring(opts.shown) .. (opts.tied and "=" or "")) or nil
	b.badge:SetText(badge or "")
	b.badge:SetShown(badge ~= nil)
	b.badge:SetTextColor(BP.Color(opts.shown == 1 and "accent" or "text"))
	b.tick:SetShown(role ~= nil and opts.yours or false)
	b.raid = role ~= nil and isRaidGear(id) or nil
	b.raidMark:SetShown(b.raid or false)
	b:SetShown(id ~= nil or role == nil)
end

-- One slot's row: its name, what you wear, then its pick and its best, the
-- fan running away from the middle (dir -1 on the left, 1 on the right).
local function makeRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(FAN_W + 4, ROW_H)
	r.wash = K.tex(r, "BACKGROUND", "accent"); r.wash:SetAllPoints(); r.wash:SetAlpha(0.08)
	r.label = K.text(r, "small", "textMuted")
	r.worn = makeIcon(r)
	r.fan = { makeIcon(r), makeIcon(r) }
	return r
end

local function layoutRow(r, dir)
	r.worn:ClearAllPoints()
	r.label:ClearAllPoints()
	if dir < 0 then
		r.worn:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
		for i, b in ipairs(r.fan) do
			b:ClearAllPoints(); b:SetPoint("RIGHT", i == 1 and r.worn or r.fan[i - 1], "LEFT", -(i == 1 and GAP + 6 or GAP), 0)
		end
		r.label:SetPoint("TOPRIGHT", r.worn, "BOTTOMRIGHT", 0, -1)
		r.label:SetJustifyH("RIGHT")
	else
		r.worn:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
		for i, b in ipairs(r.fan) do
			b:ClearAllPoints(); b:SetPoint("LEFT", i == 1 and r.worn or r.fan[i - 1], "RIGHT", i == 1 and GAP + 6 or GAP, 0)
		end
		r.label:SetPoint("TOPLEFT", r.worn, "BOTTOMLEFT", 0, -1)
		r.label:SetJustifyH("LEFT")
	end
end

-- "Swap to": every item the plan's list has for a slot, the best few of
-- each source side by side (as FLBiS lists them), and a click pins one.
local SWAP_KINDS = { "owned", "quests", "dungeons", "crafting", "vendors", "auction", "farming", "faire", "raids", "pvp" }
local SWAP_NAME = { best = "Best upgrades", skipped = "Skipped", owned = "Yours", quests = "Quests", dungeons = "Dungeons", crafting = "Crafted", vendors = "Vendors",
	auction = "Auction House", farming = "Farming", faire = "Darkmoon Faire", raids = "Raids", pvp = "PvP" }
local SWAP_ROW_H, SWAP_HEAD_H = 34, 26
local SWAP_BEST = 8 -- the Best upgrades section's rows

-- The slot's choices by source, in SWAP_KINDS order: { { kind, items } }.
function V.SwapColumns(e)
	local byKind, seen = {}, {}
	local function add(c)
		local k = c.kind .. ":" .. c.id
		if seen[k] then return end
		seen[k] = true
		byKind[c.kind] = byKind[c.kind] or {}
		table.insert(byKind[c.kind], c)
	end
	for _, c in ipairs(e and e.choices or {}) do add(c) end
	-- The wider list (each source's best ten, scored now), past the plan's own.
	local slotKey = e and e.slot and (e.slot.key or e.slot)
	local wide, totals
	if slotKey and BP.SwapWide then wide, totals = BP.SwapWide(slotKey) end
	V.lastTotals = totals
	for _, c in ipairs(wide or {}) do add(c) end
	for _, list in pairs(byKind) do
		table.sort(list, function(a, b) return (a.score or 0) > (b.score or 0) end)
	end
	local cols = {}
	for _, k in ipairs(SWAP_KINDS) do
		if byKind[k] then cols[#cols + 1] = { kind = k, items = byKind[k] }; byKind[k] = nil end
	end
	for k, items in pairs(byKind) do cols[#cols + 1] = { kind = k, items = items } end
	-- Items you skipped that go in this slot: last, to bring back.
	local key = e and e.slot and (e.slot.key or e.slot)
	local skips = key and BP.Settings().skips
	if skips and BP.Sets and BP.Sets.SlotKey then
		local base = tostring(key):gsub("%d", "")
		local out = {}
		for id in pairs(skips) do
			local k = BP.Sets.SlotKey(id)
			if k and k:gsub("%d", "") == base then out[#out + 1] = { id = id, kind = "skipped" } end
		end
		table.sort(out, function(a, b) return a.id < b.id end)
		if #out > 0 then cols[#cols + 1] = { kind = "skipped", items = out } end
	end
	return cols
end


-- The slot's options as the middle lists them: what you wear, then each
-- source's best (the plan's own list and the wider one, BP.SwapWide), each
-- with where it comes from and its upgrade over what you wear. Giving up a
-- worn set piece (your Tier 0.5) costs its bonus: named, and counted in the
-- upgrade. { worn = { id, score }, sections = { { kind, total, items } },
-- rolls = any random-roll item }.
local function flbScore(item, off)
	local FLB = BP.FLB and BP.FLB()
	if not (FLB and FLB.ScoreItem and item) then return nil end
	local ok, v = pcall(FLB.ScoreItem, item, off)
	return (ok and type(v) == "number") and v or nil
end
local function bonusWorth(stats, plan)
	local FLB = BP.FLB and BP.FLB()
	local line = plan and plan.lines and plan.lines[1]
	if not (stats and FLB and FLB.GetWeights and line) then return 0 end
	local _, classFile = UnitClass("player")
	local ok, w = pcall(FLB.GetWeights, classFile, line.spec, UnitLevel("player") or 60, line.setup)
	if not (ok and type(w) == "table") then return 0 end
	local t = 0
	for k, v in pairs(stats) do t = t + v * (w[k] or 0) end
	return t
end
function V.SwapList(key)
	local plan = BP.LastPlan
	local e = entryFor(plan, key)
	if not e then return nil end
	local def = slotDef(key)
	local off = key == "offhand"
	local wornId = worn(key)
	local link = def and def.inv and GetInventoryItemLink and GetInventoryItemLink("player", def.inv)
	local wornScore = wornId and (flbScore(link or wornId, off) or flbScore(wornId, off)) or 0
	local s = BP.Settings()
	local pinned = s.pins and s.pins[key]
	local pick = e.pick and e.pick.id
	local cols = V.SwapColumns(e)
	local totals = V.lastTotals or {}
	local out = { worn = wornId and { id = wornId, score = wornScore } or nil, sections = {}, rolls = false }
	local Sets = BP.Sets
	for _, col in ipairs(cols) do
		local sec = { kind = col.kind, total = math.max(totals[col.kind] or 0, #col.items), items = {} }
		for _, c in ipairs(col.items) do
			if c.id ~= wornId then
				local rec = BP.ItemRec and BP.ItemRec(c.id)
				local roll = rec and not rec.flb and BP.RollFree and BP.RollFree(rec) or false
				if roll then out.rolls = true end
				local loss
				if wornId and Sets and Sets.LossOf then
					local ok, l = pcall(Sets.LossOf, c.id, wornId)
					if ok and l and l.lost then loss = { text = l.lost, name = l.name, n = l.from, worth = bonusWorth(l.lostStats, plan) } end
				end
				local delta = c.score and (c.score - wornScore - (loss and loss.worth or 0)) or nil
				local gainPct = (delta and wornScore > 0) and (delta / wornScore * 100) or nil
				sec.items[#sec.items + 1] = { id = c.id, score = c.score, kind = c.kind, roll = roll, loss = loss, delta = delta, gainPct = gainPct,
					where = whereText(c.id, 1)[1], pinned = c.id == pinned, pick = c.id == pick,
					have = (Sets and Sets.Have and Sets.Have(c.id)) or false, skipped = c.kind == "skipped" }
			end
		end
		-- Best gain first within a source too (a set bonus given up counts).
		table.sort(sec.items, function(a, b)
			if (a.delta or -1e9) ~= (b.delta or -1e9) then return (a.delta or -1e9) > (b.delta or -1e9) end
			return a.id < b.id
		end)
		if #sec.items > 0 then out.sections[#out.sections + 1] = sec end
	end
	-- On top: the biggest gains over what you wear, from any source.
	local best, seen = {}, {}
	for _, sec in ipairs(out.sections) do
		if sec.kind ~= "skipped" then
			for _, it in ipairs(sec.items) do
				if (it.delta or 0) > 0 and not seen[it.id] then
					seen[it.id] = true
					local copy = {}
					for k, v in pairs(it) do copy[k] = v end
					copy.from = SWAP_NAME[it.kind] or it.kind
					best[#best + 1] = copy
				end
			end
		end
	end
	table.sort(best, function(a, b) if a.delta ~= b.delta then return a.delta > b.delta end return a.id < b.id end)
	for i = #best, SWAP_BEST + 1, -1 do best[i] = nil end
	if #best > 0 then table.insert(out.sections, 1, { kind = "best", total = #best, items = best }) end
	return out
end

-- Swap to: the slot's options in the middle, in place of your character.
function V.ShowSwap(key)
	state.slot, state.list = key, true
	if BP.Toggle and not (page and page:IsShown()) then BP.Toggle("bis") end
	V.Render()
end
function V.HideSwap()
	state.list = nil
	V.Render()
end

local function pinItem(key, id)
	local s = BP.Settings()
	s.pins[key] = id
	s.skips[id] = nil
	state.list = nil
	BP.Print("Pinned " .. K.itemName(id) .. " to " .. slotLabel(key) .. ". Optimizing your plan around it.")
	if BP.RunOptimize then BP.RunOptimize() end
end

-- The list's rows, drawn into the middle's scroll area.
local function drawSwap(d, key)
	local L = d.list
	local data = V.SwapList(key)
	L.title:SetText("Swap " .. slotLabel(key) .. " to  " .. K.colored("textMuted", "click one to pin it: your plan is made around it"))
	for _, h in ipairs(L.heads) do h:Hide() end
	for _, r in ipairs(L.rows) do r:Hide() end
	local child = L.scroll.child
	local y, hi, ri = 0, 0, 0
	local W = (L.scroll:GetWidth() or 400)
	local function head(text)
		hi = hi + 1
		local h = L.heads[hi]
		if not h then h = K.text(child, "small", "accent"); L.heads[hi] = h end
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 6, -(y + 8))
		h:SetText(text); h:Show()
		y = y + SWAP_HEAD_H
	end
	local function row(it, wornRow)
		ri = ri + 1
		local r = L.rows[ri]
		if not r then
			r = CreateFrame("Button", nil, child)
			r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.06)
			r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(24, 24); r.icon:SetPoint("LEFT", 4, 0)
			r.name = K.text(r, "body", "text"); r.name:SetPoint("TOPLEFT", 34, -2); r.name:SetPoint("RIGHT", -110, 0)
			r.name:SetWordWrap(false); r.name:SetJustifyH("LEFT")
			r.where = K.text(r, "small", "textMuted"); r.where:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2); r.where:SetPoint("RIGHT", -110, 0)
			r.where:SetWordWrap(false); r.where:SetJustifyH("LEFT")
			r.delta = K.text(r, "number", "success", "RIGHT"); r.delta:SetPoint("RIGHT", -52, 0); r.delta:SetWidth(56)
			r.score = K.text(r, "number", "textDim", "RIGHT"); r.score:SetPoint("RIGHT", -6, 0); r.score:SetWidth(44)
			r:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.item) else GameTooltip:SetHyperlink("item:" .. self.item) end
				local en = self.entry
				if en and en.loss then
					GameTooltip:AddLine("Gives up your " .. en.loss.name .. " " .. en.loss.n .. "-piece bonus: " .. en.loss.text
						.. (en.loss.worth > 0 and string.format(" (worth %.1f, counted in the upgrade)", en.loss.worth) or ""), 1, 0.5, 0.3, true)
				end
				if en and en.roll then
					GameTooltip:AddLine((BP.WishRoll and BP.WishRoll(self.item))
						and ("Random roll: scored as the roll on your FLBiS wish list. About 1 drop in " .. math.floor(1 / (BP.ROLL_SHARE or 0.1) + 0.5) .. " is that roll.")
						or "Random roll: only its armor counts. Wish-list it in FLBiS with the roll you want, and it's scored as that roll.", 1, 0.82, 0, true)
				end
				if not self.wornRow then
					GameTooltip:AddLine(self.skipped and "Skipped. Click: pin it.  Right-click: bring it back."
						or self.isPin and "Pinned. Right-click: unpin." or "Click: pin to this slot.", 0.5, 0.5, 0.5, true)
				end
				GameTooltip:Show()
			end)
			r:SetScript("OnLeave", function() GameTooltip:Hide() end)
			L.rows[ri] = r
		end
		r.item, r.entry, r.wornRow, r.isPin, r.skipped = it.id, it, wornRow, it.pinned, it.skipped
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetSize(W - 8, SWAP_ROW_H - 2)
		r.icon:SetTexture(K.itemIcon(it.id))
		local cr, cg, cb = K.itemColor(it.id)
		-- A wished roll: its own name ("Tearfall Bracers of Shadow Wrath").
		local roll = BP.WishRoll and BP.WishRoll(it.id)
		local rollName = roll and C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(roll)
		r.name:SetText((wornRow and K.colored("textMuted", "Worn  ") or "") .. (rollName or K.itemName(it.id)) .. (it.roll and K.colored("warning", "*") or "")
			.. ((it.have and not wornRow) and (" " .. BP.InlineIcon("check", 11, "success")) or "")
			.. (it.pinned and (" " .. K.colored("accent", "pinned")) or (it.pick and (" " .. K.colored("textMuted", "your pick")) or "")))
		r.name:SetTextColor(cr, cg, cb)
		r.where:SetText((it.from and (it.from .. "  ·  ") or "") .. (it.where or "") .. (it.loss and K.colored("danger", "  ·  loses " .. it.loss.name .. " " .. it.loss.n .. "-piece") or ""))
		if it.delta and not wornRow then
			r.delta:SetText(it.gainPct and string.format("%s%d%%", it.gainPct >= 0 and "+" or "", math.floor(it.gainPct + (it.gainPct >= 0 and 0.5 or -0.5)))
				or string.format("%s%.1f", it.delta >= 0 and "+" or "", it.delta))
			r.delta:SetTextColor(BP.Color(it.delta > 0 and "success" or "textMuted"))
		else
			r.delta:SetText("")
		end
		r.score:SetText(it.score and string.format("%.1f", it.score) or "")
		r:SetScript("OnClick", function(self, button)
			if self.wornRow then return end
			local s = BP.Settings()
			if button == "RightButton" then
				if self.skipped then
					s.skips[self.item] = nil
					state.list = nil
					BP.Print("Brought back " .. K.itemName(self.item) .. ". Optimizing your plan.")
					if BP.RunOptimize then BP.RunOptimize() end
				elseif s.pins[key] == self.item then
					s.pins[key] = nil
					state.list = nil
					BP.Print("Unpinned " .. K.itemName(self.item) .. ". Optimizing your plan.")
					if BP.RunOptimize then BP.RunOptimize() end
				end
				return
			end
			pinItem(key, self.item)
		end)
		r:Show()
		y = y + SWAP_ROW_H
	end
	if not data or #data.sections == 0 then
		L.empty:SetText("Nothing else on the list for " .. slotLabel(key) .. ". Optimize again to fill it.")
		L.empty:Show()
		child:SetHeight(1)
		return
	end
	L.empty:Hide()
	if data.worn then row({ id = data.worn.id, score = data.worn.score, where = whereText(data.worn.id, 1)[1] }, true) end
	for _, sec in ipairs(data.sections) do
		local raidNext = sec.kind == "raids" and not (BP.Settings().content and BP.Settings().content.raids)
		head(string.upper(SWAP_NAME[sec.kind] or tostring(sec.kind)) .. (raidNext and ": NEXT" or "")
			.. K.colored("textMuted", (sec.kind ~= "skipped" and sec.total > #sec.items) and ("   top " .. #sec.items .. " of " .. sec.total) or ""))
		for _, it in ipairs(sec.items) do row(it) end
	end
	L.foot:SetText(data.rolls and K.colored("warning", "*") .. K.colored("textMuted", " random roll: scored as the roll on your FLBiS wish list (about 1 drop in " .. math.floor(1 / (BP.ROLL_SHARE or 0.1) + 0.5) .. " is it), else only its armor") or "")
	child:SetHeight(y + 8)
	L.scroll:UpdateThumb()
end
V.DrawSwap = drawSwap

local function specName(spec)
	spec = tostring(spec or "")
	return (BP.SPEC_NAMES and BP.SPEC_NAMES[spec:lower()]) or (spec:gsub("^%l", string.upper))
end

function V.Build(p)
	K = BP.UIKit
	page = p
	ui = { rows = {} }
	V.ui = ui
	ui.title = K.text(p, "display", "text")
	ui.title:SetPoint("TOPLEFT", INSET, -INSET)
	ui.title:SetText("Gear")
	ui.sub = K.text(p, "small", "textDim")
	ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
	ui.note = K.text(p, "small", "warning")
	ui.note:SetPoint("TOPLEFT", ui.sub, "BOTTOMLEFT", 0, -4)
	ui.note:SetPoint("RIGHT", p, "RIGHT", -180, 0) -- (clear of the FLBiS button)
	ui.legend = K.text(p, "small", "textMuted")
	ui.legend:SetPoint("BOTTOMLEFT", INSET, 6)
	ui.legend:SetPoint("RIGHT", p, "RIGHT", -INSET, 0) -- kept inside the window
	ui.legend:SetWordWrap(false)
	ui.flbis = K.pill(p, "Open FLBiS", openFLBiS)
	ui.flbis:SetHeight(22); ui.flbis:SetWidth(ui.flbis.label:GetStringWidth() + 26)
	ui.flbis:SetPoint("TOPRIGHT", -INSET, -INSET)
	ui.flbis.tooltip = function(tt)
		tt:AddLine("Forever Leveling BiS")
		tt:AddLine("Every item for each slot, by source, with its gain. This tab keeps to your plan.", 0.7, 0.7, 0.7, true)
	end
	ui.empty = K.text(p, "body", "textMuted", "CENTER")
	ui.empty:SetPoint("CENTER")
	ui.empty:SetWordWrap(true); ui.empty:SetWidth(420)
	ui.doll = CreateFrame("Frame", nil, p)
	ui.doll:SetPoint("TOPLEFT", INSET, -78); ui.doll:SetPoint("BOTTOMRIGHT", -INSET, INSET + 14)
	for _, key in ipairs(LEFT) do local r = makeRow(ui.doll); layoutRow(r, -1); ui.rows[key] = r end
	for _, key in ipairs(RIGHT) do local r = makeRow(ui.doll); layoutRow(r, 1); ui.rows[key] = r end
	for _, key in ipairs(BOTTOM) do local r = makeRow(ui.doll); layoutRow(r, 1); ui.rows[key] = r end
	-- The middle: your character, then the chosen slot's pick and best in words.
	local d = CreateFrame("Frame", nil, ui.doll)
	d.bg = K.tex(d, "BACKGROUND", "panelAlt"); d.bg:SetAllPoints(); d.bg:SetAlpha(0.6)
	-- Your race's backdrop from the game's Dressing Room (its four pieces,
	-- 318 by 383 as the Dressing Room lays them), behind your character.
	d.backdrop = CreateFrame("Frame", nil, d)
	d.backdrop:SetSize(318, 383)
	d.backdrop:SetPoint("CENTER", d, "CENTER", 0, TEXT_H / 2)
	d.backdrop:SetAlpha(0.9)
	-- (the bottom two are square files whose picture is their top half, as
	-- the Dressing Room crops them: drawn whole, they left a band under it)
	local PIECES = { { 256, 255, 0, 1, "TOPLEFT", 0, 0, 1 }, { 62, 255, 0, 62 / 64, "TOPLEFT", 256, 0, 1 },
		{ 256, 128, 0, 1, "TOPLEFT", 0, -255, 0.5 }, { 62, 128, 0, 62 / 64, "TOPLEFT", 256, -255, 0.5 } }
	d.backPieces = {}
	for i, pc in ipairs(PIECES) do
		local t = d.backdrop:CreateTexture(nil, "BACKGROUND", nil, 1)
		t:SetSize(pc[1], pc[2]); t:SetPoint(pc[5], pc[6], pc[7])
		t:SetTexCoord(pc[3], pc[4], 0, pc[8])
		d.backPieces[i] = t
	end
	-- The words: under your character, the chosen slot's pick and best.
	d.text = CreateFrame("Frame", nil, d)
	d.text:SetPoint("BOTTOMLEFT"); d.text:SetPoint("BOTTOMRIGHT")
	d.text:SetHeight(TEXT_H)
	d.textBg = K.tex(d.text, "BACKGROUND", "panelAlt"); d.textBg:SetAllPoints(); d.textBg:SetAlpha(0.8)
	-- Your character in the plan's picks, in the game's model frame.
	d.model = CreateFrame("DressUpModel", nil, d)
	d.model:SetPoint("TOPLEFT", 4, -4); d.model:SetPoint("BOTTOMRIGHT", d.text, "TOPRIGHT", -4, 4)
	-- The backdrop fills the character's part, cut at its edges.
	d.scene = CreateFrame("Frame", nil, d)
	d.scene:SetAllPoints(d.model)
	if d.scene.SetClipsChildren then d.scene:SetClipsChildren(true) end
	d.backdrop:SetParent(d.scene)
	d.backdrop:ClearAllPoints(); d.backdrop:SetPoint("CENTER")
	-- Its four pieces stretched to fill the area exactly (V.Render sizes them
	-- from the layout's own numbers: the game's reported size lagged a draw).
	function d.FitBackdrop(w, h)
		if not (w and h and w > 0 and h > 0) then return end
		local lw, rw, th, bh = w * 256 / 318, w * 62 / 318, h * 255 / 383, h * 128 / 383
		local P, sc = d.backPieces, d.scene
		P[1]:SetSize(lw, th); P[1]:ClearAllPoints(); P[1]:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, 0)
		P[2]:SetSize(rw, th); P[2]:ClearAllPoints(); P[2]:SetPoint("TOPLEFT", sc, "TOPLEFT", lw, 0)
		P[3]:SetSize(lw, bh); P[3]:ClearAllPoints(); P[3]:SetPoint("TOPLEFT", sc, "TOPLEFT", 0, -th)
		P[4]:SetSize(rw, bh); P[4]:ClearAllPoints(); P[4]:SetPoint("TOPLEFT", sc, "TOPLEFT", lw, -th)
	end
	d.model:EnableMouse(true)
	d.model:SetScript("OnMouseDown", function(self) self.turning = GetCursorPosition() end)
	d.model:SetScript("OnMouseUp", function(self) self.turning = nil end)
	d.model:SetScript("OnUpdate", function(self)
		if not self.turning then return end
		local x = GetCursorPosition()
		self.facing = (self.facing or 0) + (x - self.turning) * 0.02
		self.turning = x
		if self.SetFacing then self:SetFacing(self.facing) end
	end)
	-- The whole body in view: the camera back from the game's close default,
	-- set again once the model has loaded; the wheel zooms.
	function d.model:Frame()
		if self.SetPortraitZoom then pcall(self.SetPortraitZoom, self, 0) end
		if self.SetCamDistanceScale then pcall(self.SetCamDistanceScale, self, state.zoom or 1.35) end
		if self.SetPosition then pcall(self.SetPosition, self, 0, 0, 0) end
		if self.SetFacing then pcall(self.SetFacing, self, self.facing or 0) end
	end
	d.model:SetScript("OnModelLoaded", function(self) self:Frame() end)
	d.model:EnableMouseWheel(true)
	d.model:SetScript("OnMouseWheel", function(self, delta)
		state.zoom = math.max(0.8, math.min(2.4, (state.zoom or 1.35) - delta * 0.1))
		self:Frame()
	end)
	d.model:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Your character in your plan's picks")
		GameTooltip:AddLine("Drag to turn, scroll to zoom.", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	d.model:SetScript("OnLeave", function() GameTooltip:Hide() end)
	d.title = K.text(d.text, "label", "text"); d.title:SetPoint("TOPLEFT", 12, -10)
	d.swap = K.pill(d.text, "Swap to", function() if state.slot then V.ShowSwap(state.slot) end end)
	d.swap:SetHeight(20); d.swap:SetWidth(d.swap.label:GetStringWidth() + 24)
	d.swap:SetPoint("TOPRIGHT", -8, -8)
	d.swap.tooltip = function(tt)
		tt:AddLine("Swap to")
		tt:AddLine("Every item on the list for this slot, the best of each source. Click one to pin it.", 0.7, 0.7, 0.7, true)
	end
	d.title:SetPoint("RIGHT", d.swap, "LEFT", -8, 0); d.title:SetWordWrap(false); d.title:SetJustifyH("LEFT")
	d.sub = K.text(d.text, "small", "textMuted"); d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -3)
	d.sub:SetPoint("RIGHT", -8, 0); d.sub:SetJustifyH("LEFT")
	d.lines = {}
	for i = 1, 2 do
		local l = CreateFrame("Frame", nil, d.text)
		l:SetHeight(32)
		l.n = K.text(l, "label", "textMuted", "CENTER"); l.n:SetPoint("LEFT", 0, 0); l.n:SetWidth(36)
		l.name = K.text(l, "body", "text"); l.name:SetPoint("TOPLEFT", 40, -1); l.name:SetPoint("RIGHT", -60, 0)
		l.where = K.text(l, "small", "textMuted"); l.where:SetPoint("TOPLEFT", l.name, "BOTTOMLEFT", 0, -2); l.where:SetPoint("RIGHT", -8, 0)
		l.pct = K.text(l, "number", "textDim", "RIGHT"); l.pct:SetPoint("TOPRIGHT", -8, -1)
		d.lines[i] = l
	end
	-- Layers, back to front: the backdrop, the character, the words.
	local base = d:GetFrameLevel() or 1
	d.scene:SetFrameLevel(base + 1)
	d.backdrop:SetFrameLevel(base + 1)
	d.model:SetFrameLevel(base + 2)
	d.text:SetFrameLevel(base + 4)
	-- Swap to: the slot's options, over the middle in place of your character.
	local L = CreateFrame("Frame", nil, d)
	L:SetAllPoints(d)
	L:SetFrameLevel(base + 6)
	L.bg = K.tex(L, "BACKGROUND", "panelAlt"); L.bg:SetAllPoints()
	L.title = K.text(L, "label", "text"); L.title:SetPoint("TOPLEFT", 10, -10); L.title:SetPoint("RIGHT", -70, 0)
	L.title:SetWordWrap(false); L.title:SetJustifyH("LEFT")
	L.close = K.pill(L, "Back", function() V.HideSwap() end)
	L.close:SetHeight(20); L.close:SetWidth(L.close.label:GetStringWidth() + 24)
	L.close:SetPoint("TOPRIGHT", -8, -8)
	L.close.tooltip = function(tt) tt:AddLine("Back to your character") end
	L.head = K.text(L, "small", "textMuted", "RIGHT"); L.head:SetPoint("TOPRIGHT", -14, -34)
	L.head:SetText("upgrade      score")
	L.scroll = K.scrollArea(L)
	L.scroll:SetPoint("TOPLEFT", 6, -50); L.scroll:SetPoint("BOTTOMRIGHT", -6, 24)
	L.empty = K.text(L, "body", "textMuted", "CENTER"); L.empty:SetPoint("CENTER"); L.empty:SetWidth(300)
	L.foot = K.text(L, "small", "textMuted"); L.foot:SetPoint("BOTTOMLEFT", 10, 6); L.foot:SetPoint("RIGHT", -10, 0)
	L.foot:SetJustifyH("LEFT")
	L.heads, L.rows = {}, {}
	L:Hide()
	d.list = L
	ui.detail = d
	p:SetScript("OnSizeChanged", function() if p:IsShown() then V.Render() end end)
	-- A new plan, or talents swapped: draw again.
	BP.On("SPEC", function() if page and page:IsShown() then V.Render() end end)
	BP.On("PLAN", function() if page and page:IsShown() then V.Render() end end)
end

-- Raid gear as some slot's BiS: a raid-only drop, or Forever's Tier 1 (its
-- Malleable Essence comes from raid loot). Lower on a list doesn't count:
-- then the raid lists are pre-raid's.
local function raidSlots(plan)
	local out = {}
	for _, e in ipairs(plan and plan.slots or {}) do
		if isRaidGear(e.top and e.top[1]) then out[#out + 1] = slotLabel(e.slot and e.slot.key or e.slot):lower() end
	end
	return out
end

local function targetText(plan)
	local mode = plan.targetMode
	for _, t in ipairs(BP.TARGETS or {}) do if t.key == mode then return t.label end end
	return "Level " .. tostring(plan.target or "?")
end

function V.Render()
	if not (page and page:IsShown()) then return end
	local plan = BP.LastPlan
	local any = false
	for _, e in ipairs(plan and plan.slots or {}) do if e.top and #e.top > 0 then any = true; break end end
	ui.doll:SetShown(any)
	ui.legend:SetShown(any)
	if not any then
		ui.sub:SetText("")
		ui.note:Hide()
		ui.empty:SetText(plan and "This plan was made before BiS Path kept each slot's list. Optimize in the Plan tab once to fill it in."
			or "Optimize in the Plan tab: this tab shows your plan's pick for each slot.\nTo browse every item for a slot, open Forever Leveling BiS.")
		ui.empty:Show()
		return
	end
	ui.empty:Hide()
	-- Raids on, and still none of their gear: say why, so it doesn't look broken.
	local raidsOn = plan.targetMode == "bis"
	local rs = raidsOn and raidSlots(plan) or {}
	ui.note:SetShown(raidsOn and #rs <= 3)
	ui.note:SetText((#rs == 0 and "No slot's best is raid gear yet" or ("Only " .. table.concat(rs, ", ") .. (#rs == 1 and " has" or " have") .. " raid gear as its best"))
		.. ". Hyjal Summit and Barrow Deeps loot isn't in Polestar's data yet.")
	local spec = specName(plan.spec)
	-- The spec's gear set: what "you wear" means here when it isn't on.
	wornFrom = nil
	local setNote = ""
	if plan.spec and BP.GearSetSpecs then
		local gs = BP.GearSetSpecs()[tostring(plan.spec):lower()]
		if gs then
			if gs.equipped then setNote = "  ·  " .. K.colored("success", "wearing your " .. spec .. " set (" .. gs.name .. ")")
			else
				wornFrom = gs.items
				setNote = "  ·  " .. K.colored("textDim", "compared with your " .. spec .. " set (" .. gs.name .. ")")
			end
		end
	end
	local W = ui.doll:GetWidth() or 900
	ROW_H = math.max(50, math.min(64, math.floor(((ui.doll:GetHeight() or 400)) / #RIGHT)))
	-- Rows down each side; the weapons under the middle.
	local first
	local doneCount, slotCount, upgrades = 0, 0, 0
	local ench = (BP.Enchants and BP.Enchants.All(plan)) or {}
	V.lastEnchants = ench
	local function draw(key, r, x, y, anchor)
		local v = slotView(plan, key)
		local otherWorn = PAIR[key] and worn(PAIR[key]) or nil
		r.slotKey = key
		r.worn.slotKey = key
		fill(r.worn, v.worn, nil, { shown = v.wornRank and v.shownRank[v.wornRank], tied = v.wornRank and v.tied[v.wornRank], done = v.finished, held = v.base ~= nil and not v.done })
		-- The enchant on what you wear (the slots that take one).
		local en = ench[key]
		r.worn.enchant = (v.worn and en) or nil
		local mark = r.worn.enchant and (en.enchanted or en.best)
		r.worn.ench:SetShown(mark and true or false)
		if mark then
			if en.enchanted then r.worn.ench:SetVertexColor(BP.Color("success"))
			else r.worn.ench:SetVertexColor(VIOLET[1], VIOLET[2], VIOLET[3]) end
		end
		-- Already wearing the slot's best, or the plan's pick for it: gold.
		-- Holding its base, with only the upgrade quest left: blue.
		local c = v.done and DONE_GOLD or DONE_BLUE
		if v.finished then BP.Border(r.worn, c[1], c[2], c[3], 1) end
		doneFrame(r.worn, v.finished, c)
		r.done = v.finished
		-- Out from it: the pick, then the best when it's another item. A done
		-- slot shows neither: there's nothing left to get.
		local show = {}
		if not v.done then
			if v.pick and v.pick ~= v.worn then show[#show + 1] = { v.pick, "pick", v.pickRank } end
			if v.best and v.best ~= v.pick and v.best ~= v.worn then show[#show + 1] = { v.best, "best", 1 } end
		end
		for i, b in ipairs(r.fan) do
			local s = show[i]
			b.slotKey = key
			if s then
				local id, rank = s[1], s[3]
				local pct = (s[2] == "pick") and v.e and v.e.pct or nil
				fill(b, id, s[2], { pct = pct, shown = rank and v.shownRank[rank], tied = rank and v.tied[rank] or nil,
					yours = (BP.Sets and BP.Sets.Have(id)) or false,
					-- Worn in the pair's other slot: dimmed.
					dim = id == otherWorn, other = id == otherWorn,
					-- The best not picked: why (the optimizer's line).
					why = s[2] == "best" and v.e and v.e.top and v.e.top[1] == id and v.e.bestWhy or nil,
					-- Its base is yours: only the upgrade quest left.
					base = s[2] == "pick" and v.base or nil, baseMissing = s[2] == "pick" and v.baseMissing or nil })
			else
				fill(b, nil, "pick", {})
			end
		end
		r.label:SetText(slotLabel(key))
		r.label:SetTextColor(BP.Color(r.done and "accent" or "textMuted"))
		r.wash:SetShown(state.slot == key)
		r:SetHeight(ROW_H - 2)
		r:ClearAllPoints(); r:SetPoint(anchor, ui.doll, "TOPLEFT", x, -y)
		r:Show()
		if #v.top > 0 or v.pick then
			slotCount = slotCount + 1
			if v.finished then doneCount = doneCount + 1 end
			if v.base then upgrades = upgrades + 1 end
		end
		if not first and not v.finished and #show > 0 then first = key end
	end
	-- The middle at most MID_MAX wide, the columns beside it, all centred.
	local midW = math.min(MID_MAX, W - 2 * (FAN_W + 24))
	local m = math.max(0, (W - midW - 2 * (FAN_W + 24)) / 2)
	local midX = m + FAN_W + 24
	for i, key in ipairs(LEFT) do draw(key, ui.rows[key], m + FAN_W + 4, (i - 1) * ROW_H, "TOPRIGHT") end
	for i, key in ipairs(RIGHT) do draw(key, ui.rows[key], W - m - FAN_W - 4, (i - 1) * ROW_H, "TOPLEFT") end
	local fullH = ui.doll:GetHeight() or (#RIGHT * ROW_H)
	-- The weapons side by side along the bottom of the middle.
	local rowW, wgap = FAN_W + 4, 12
	local wx = midX + math.max(0, (midW - (#BOTTOM * rowW + (#BOTTOM - 1) * wgap)) / 2)
	for i, key in ipairs(BOTTOM) do
		draw(key, ui.rows[key], wx + (i - 1) * (rowW + wgap), fullH - ROW_H, "TOPLEFT")
	end
	local weapons = plan.setup and BP.SETUP_LABEL and BP.SETUP_LABEL[plan.setup]
	ui.sub:SetText(spec .. "  ·  from your plan (" .. targetText(plan) .. ")  ·  "
		.. (weapons and (weapons .. "  ·  ") or "")
		.. K.colored(doneCount == slotCount and "success" or "text", doneCount .. " of " .. slotCount .. " slots done")
		.. (upgrades > 0 and K.colored("textMuted", " (" .. upgrades .. " waiting on an upgrade quest)") or "") .. setNote)
	ui.legend:SetText("Worn, pick, " .. K.colored("accent", "BiS") .. "    "
		.. "|cffffd100Gold|r done    |cff4099ffBlue|r lower rank owned    " .. BP.InlineIcon("check", 11, "success") .. " have it    "
		.. "|cffb880ff" .. "Enchant|r to get    Right-click: pin, or swap on what you wear")
	-- The middle: the chosen slot, else the first with something to get.
	if not (state.slot and ui.rows[state.slot]) then state.slot = first or "head" end
	for k, r in pairs(ui.rows) do r.wash:SetShown(k == state.slot) end
	local d = ui.detail
	d:ClearAllPoints()
	d:SetPoint("TOPLEFT", ui.doll, "TOPLEFT", midX, 0)
	local dw, dh = math.max(200, midW), math.max(TEXT_H + 160, fullH - ROW_H - 8)
	d:SetSize(dw, dh)
	-- The character's part: the middle less its 4 px inset and the words.
	d.FitBackdrop(dw - 8, dh - TEXT_H - 8)
	-- The backdrop: your race's Dressing Room scene, fit to the character's part.
	local race = UnitRace and select(2, UnitRace("player"))
	if race and d.backRace ~= race then
		d.backRace = race
		for i, t in ipairs(d.backPieces) do t:SetTexture("Interface\\DressUpFrame\\DressUpBackground-" .. race .. i) end
	end
	-- Your character in the plan's picks (what you wear stays where a slot is
	-- done or has no pick), dressed again when the plan changes.
	if d.dressed ~= plan then
		d.dressed = plan
		d.model:SetUnit("player")
		d.model:Frame()
		for _, en in ipairs(plan.slots or {}) do
			local id = en.pick and en.pick.id
			if id then pcall(d.model.TryOn, d.model, "item:" .. id) end
		end
	end
	local key = state.slot
	-- Swap to open: the list in place of your character and words.
	local listing = state.list and true or false
	d.list:SetShown(listing)
	d.scene:SetShown(not listing)
	d.text:SetShown(not listing)
	d.model:SetShown(not listing)
	if listing then
		d:Show()
		drawSwap(d, key)
		return
	end
	local v = slotView(plan, key)
	local function rankText(i) return (v.tied[i] and "=" or "") .. RANK_LABEL[v.shownRank[i] or i] end
	d.title:SetText((slotLabel(key)) .. "  " .. K.colored("textMuted", "your plan's pick, and the best by your spec's score"))
	local wornLine = v.worn and ("You wear " .. K.itemName(v.worn)
		.. (v.beats and K.colored("success", "  ·  done: nothing on the list beats it, set bonuses counted")
			or v.done and K.colored("success", "  ·  done")
			or v.base and K.colored("success", "  ·  done but the upgrade")
			or (v.wornRank and K.colored("textMuted", "  ·  your " .. rankText(v.wornRank))) or K.colored("textMuted", "  ·  not on the list")))
		or "Nothing worn"
	if v.base then wornLine = (v.worn and wornLine or "Nothing worn") .. "\n" .. K.colored("success", baseText(v.base, v.baseMissing)) end
	-- The enchant: what's on it, else the best to put on.
	local en = v.worn and V.lastEnchants and V.lastEnchants[key]
	local enLine = en and V.EnchantLines(en)[1]
	if enLine then
		wornLine = wornLine .. "\n" .. BP.InlineIcon("sparkle", 11) .. " " .. string.format("|cff%02x%02x%02x%s|r",
			math.floor(enLine[2] * 255), math.floor(enLine[3] * 255), math.floor(enLine[4] * 255), enLine[1])
			.. ((not en.enchanted and en.best and en.best.price) and K.colored("textMuted", "  ·  " .. BP.Money(en.best.price)) or "")
	end
	-- Done for pre-raid: the raid gear that comes next, and how much more it gives.
	local rn = v.finished and v.e and v.e.raidNext and v.e.raidNext[1]
	if rn then
		local ref = v.e.ref or 0
		local more = (ref > 0 and rn.score > ref) and string.format("  +%d%%", math.floor((rn.score / ref - 1) * 100 + 0.5)) or ""
		wornLine = wornLine .. "\n" .. K.colored("accent", "Next, from a raid: ") .. K.itemName(rn.id)
			.. K.colored("textMuted", (rn.where and ("  ·  " .. rn.where) or "") .. more .. "  ·  Swap to lists more")
	end
	d.sub:SetText(wornLine)
	d.swap:SetShown(v.e ~= nil and v.e.choices ~= nil and #v.e.choices > 0)
	-- The lines: the pick, then the best when it's another item.
	local lines = {}
	if v.pick then lines[#lines + 1] = { id = v.pick, label = (v.pick == v.best) and "BiS" or "Pick", pick = true, rank = v.pickRank } end
	if v.best and v.best ~= v.pick then lines[#lines + 1] = { id = v.best, label = "BiS", rank = 1 } end
	-- Under the words above them, however many lines those wrap to.
	local y = math.max(46 + (enLine and 14 or 0) + (rn and 14 or 0), 30 + (d.sub:GetStringHeight() or 0) + 6)
	for i, l in ipairs(d.lines) do
		local it = lines[i]
		if it then
			l:ClearAllPoints(); l:SetPoint("TOPLEFT", d.text, "TOPLEFT", 8, -y); l:SetPoint("RIGHT", d.text, "RIGHT", -4, 0)
			l.n:SetText(it.label)
			l.n:SetTextColor(BP.Color(it.label == "BiS" and "accent" or "text"))
			local mine = it.id == v.worn or (BP.Sets and BP.Sets.Have(it.id))
			local r, g, b = K.itemColor(it.id)
			l.name:SetText(K.itemName(it.id) .. (mine and ("  " .. BP.InlineIcon("check", 11, "success")) or "")
				.. (it.pick and it.label == "BiS" and ("  " .. K.colored("accent", "your pick")) or "")
				.. (it.pick and it.label ~= "BiS" and it.rank and ("  " .. K.colored("textMuted", rankText(it.rank))) or ""))
			l.name:SetTextColor(r, g, b)
			l.where:SetText(whereText(it.id, 1)[1] or "")
			l.pct:SetText((it.pick and it.label ~= "BiS" and v.e and v.e.pct) and string.format("%d%%", math.floor(v.e.pct * 100 + 0.5)) or "")
			l:Show()
			y = y + 34
		else
			l:Hide()
		end
	end
	if #lines == 0 then
		d.sub:SetText(wornLine .. K.colored("textMuted", "\nNothing for this slot in your plan."))
	end
	-- The words' box as tall as its lines (an enchant or raid line under what
	-- you wear pushed the BiS line out under it, over the weapons); your
	-- character's part gives the room.
	local th = math.max(TEXT_H, y + 6)
	d.text:SetHeight(th)
	d.FitBackdrop(dw - 8, dh - th - 8)
	d:Show()
end
