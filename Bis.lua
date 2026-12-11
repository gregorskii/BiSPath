-- BiS Path's BiS tab: your slots laid out as the character panel lays them
-- out, no model: the left column's slots down the left, the right column's
-- down the right, the weapons under the middle. Next to each slot, toward
-- the middle, what you wear; fanning out from it, the slot's best items 1st
-- to 5th by your spec's score (the plan's BiS list: any source, raids and
-- PvP only when the plan has them on). Picking a slot fills the middle with
-- its list in words: each item, its share of the best, where it comes from.
local _, ns = ...
local BP = ns.BP

local V = {}
BP.BisView = V

local K
local page, ui
-- stage: "plan" (your plan's lists) or a target looked up on its own
-- ("now", "prebis", "bis"); class: nil for yours, else a class file looked
-- up; spec: nil for your plan's, else a spec key.
local state = { slot = nil, stage = "plan", class = nil, spec = nil, tryOn = false }
V.state = state -- for tests

local ICON, GAP, INSET = 34, 6, 16
local ROW_H = 50 -- set to fit the page in V.Render (50 to 64)
local RANKS = 5
local FAN_W = (RANKS + 1) * (ICON + GAP) -- a side's worn item and its five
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
		local classFile = state.class or select(2, UnitClass("player"))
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

-- What "you wear" means on the lists shown: a spec's gear set when you look
-- at a spec whose set you don't have on (V.Render sets it), else your gear.
local wornFrom
local function worn(key)
	local sl = slotDef(key)
	if not sl then return nil end
	if wornFrom and wornFrom[sl.inv] then return wornFrom[sl.inv] end
	return GetInventoryItemID and GetInventoryItemID("player", sl.inv) or nil
end

-- Where an item comes from, in a few words: its first sources' kind and place.
local KIND_WORD = { drop = "Drop", quest = "Quest", vendor = "Vendor", craft = "Crafted", rep = "Reputation", pvp = "PvP", object = "Found", gift = "Gift" }
local function whereText(id, n)
	local rows = BP.ItemSources and BP.ItemSources(id, true) or {}
	local out = {}
	for _, row in ipairs(rows) do
		if #out >= (n or 2) then break end
		local bits = { KIND_WORD[row.type] or row.type or "?" }
		if row.label then bits[#bits + 1] = row.label end
		if row.zone and row.zone ~= row.label then bits[#bits + 1] = row.zone end
		if row.chance and row.chance > 0 and row.type == "drop" then bits[#bits + 1] = string.format("%.0f%%", row.chance) end
		out[#out + 1] = table.concat(bits, " · ")
	end
	return out
end

-- An item button: its icon in a quality frame, a rank badge in the corner,
-- a tick when it's yours.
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
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnEnter", function(self)
		if not self.item then
			if self.slotKey then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(slotLabel(self.slotKey))
				GameTooltip:AddLine(self.rank and "Nothing more on the list." or "Nothing worn.", 0.7, 0.7, 0.7)
				GameTooltip:Show()
			end
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.item)
		GameTooltip:AddLine(" ")
		local label = slotLabel(self.slotKey)
		if self.rank then
			GameTooltip:AddLine("BiS Path: " .. (self.tied and "joint " or "") .. RANK_LABEL[self.shown or self.rank] .. " for " .. label
				.. (self.pct and self.rank > 1 and string.format("  ·  %d%% of the best", math.floor(self.pct * 100 + 0.5)) or ""), BP.Color("accent"))
		else
			GameTooltip:AddLine("BiS Path: you wear this" .. (self.wornRank and ("  ·  your " .. RANK_LABEL[self.wornRank]) or "  ·  not on the list"), BP.Color("accent"))
		end
		if self.other then GameTooltip:AddLine("You wear it in your other " .. (self.slotKey:find("finger") and "ring" or "trinket") .. " slot", BP.Color("success"))
		elseif self.yours and self.rank then GameTooltip:AddLine("You have it", BP.Color("success")) end
		if self.pick then GameTooltip:AddLine("Your plan's pick for this slot", BP.Color("accent")) end
		if self.raid then GameTooltip:AddLine("Raid gear", BP.Color("danger")) end
		for _, w in ipairs(whereText(self.item, 2)) do GameTooltip:AddLine(w, 0.8, 0.8, 0.8, true) end
		if self.rank then GameTooltip:AddLine(self.lookup and "Click: show the slot." or "Click: show the slot.  Right-click: pin it to the slot.", 0.5, 0.5, 0.5, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnClick", function(self, button)
		if self.item and IsModifiedClick and IsModifiedClick("CHATLINK") then
			BP.LinkInChat(self.item)
			return
		end
		if button == "RightButton" and self.rank and self.item and self.slotKey and not self.lookup then
			BP.Settings().pins[self.slotKey] = self.item
			BP.Print("Pinned " .. K.itemName(self.item) .. " to " .. (slotLabel(self.slotKey)) .. ". Optimizing your plan around it.")
			if BP.RunOptimize then BP.RunOptimize() end
			return
		end
		state.slot = self.slotKey
		V.Render()
	end)
	return b
end

-- The gold frame of a slot you have done: 3 px, outside the icon's own
-- 1 px edge so it reads at a glance.
local DONE_W = 3
local function doneFrame(b, on)
	if not b.doneEdge then
		if not on then return end
		b.doneEdge = {}
		for i = 1, 4 do
			local t = b:CreateTexture(nil, "OVERLAY", nil, 7)
			t:SetColorTexture(1, 0.82, 0, 1)
			b.doneEdge[i] = t
		end
		local e, w = b.doneEdge, DONE_W
		e[1]:SetPoint("TOPLEFT", -w, w); e[1]:SetPoint("TOPRIGHT", w, w); e[1]:SetHeight(w)
		e[2]:SetPoint("BOTTOMLEFT", -w, -w); e[2]:SetPoint("BOTTOMRIGHT", w, -w); e[2]:SetHeight(w)
		e[3]:SetPoint("TOPLEFT", -w, 0); e[3]:SetPoint("BOTTOMLEFT", -w, 0); e[3]:SetWidth(w)
		e[4]:SetPoint("TOPRIGHT", w, 0); e[4]:SetPoint("BOTTOMRIGHT", w, 0); e[4]:SetWidth(w)
	end
	for _, t in ipairs(b.doneEdge) do t:SetShown(on) end
end

local function fill(b, id, rank, opts)
	b.item, b.rank = id, rank
	b.pct, b.yours, b.pick, b.wornRank, b.other, b.lookup = opts.pct, opts.yours, opts.pick, opts.wornRank, opts.other, opts.lookup
	b.shown, b.tied = opts.shown, opts.tied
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
	b:SetAlpha(opts.alpha or 1)
	local shown = opts.shown or rank
	local badge = rank and (tostring(shown) .. (opts.tied and "=" or "")) or (opts.wornRank and tostring(opts.wornRank)) or nil
	b.badge:SetText(badge or "")
	b.badge:SetShown(badge ~= nil and id ~= nil)
	b.badge:SetTextColor(BP.Color((shown == 1 or (not rank and opts.wornRank == 1)) and "accent" or "text"))
	b.tick:SetShown(rank ~= nil and opts.yours or false)
	b.raid = rank ~= nil and isRaidGear(id) or nil
	b.raidMark:SetShown(b.raid or false)
	b:Show()
end

-- One slot's row: its name, what you wear, then its 1st to 5th, the fan
-- running away from the middle (dir -1 on the left, 1 on the right).
local function makeRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetSize(FAN_W + 4, ROW_H)
	r.wash = K.tex(r, "BACKGROUND", "accent"); r.wash:SetAllPoints(); r.wash:SetAlpha(0.08)
	r.label = K.text(r, "small", "textMuted")
	r.worn = makeIcon(r)
	r.ranks = {}
	for i = 1, RANKS do r.ranks[i] = makeIcon(r) end
	r.rule = K.tex(r, "ARTWORK", "text"); r.rule:SetHeight(1); r.rule:SetAlpha(0.1)
	return r
end

local function layoutRow(r, dir)
	r.worn:ClearAllPoints()
	r.label:ClearAllPoints()
	r.rule:ClearAllPoints()
	if dir < 0 then
		r.worn:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -2)
		for i, b in ipairs(r.ranks) do
			b:ClearAllPoints(); b:SetPoint("RIGHT", i == 1 and r.worn or r.ranks[i - 1], "LEFT", -(i == 1 and GAP + 6 or GAP), 0)
		end
		r.label:SetPoint("TOPRIGHT", r.worn, "BOTTOMRIGHT", 0, -1)
		r.label:SetJustifyH("RIGHT")
		r.rule:SetPoint("RIGHT", r.worn, "LEFT", -1, 0); r.rule:SetPoint("LEFT", r.ranks[RANKS], "LEFT", 0, 0)
	else
		r.worn:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
		for i, b in ipairs(r.ranks) do
			b:ClearAllPoints(); b:SetPoint("LEFT", i == 1 and r.worn or r.ranks[i - 1], "RIGHT", i == 1 and GAP + 6 or GAP, 0)
		end
		r.label:SetPoint("TOPLEFT", r.worn, "BOTTOMLEFT", 0, -1)
		r.label:SetJustifyH("LEFT")
		r.rule:SetPoint("LEFT", r.worn, "RIGHT", 1, 0); r.rule:SetPoint("RIGHT", r.ranks[RANKS], "RIGHT", 0, 0)
	end
end

---------------------------------------------------------------------------
-- Stages, classes and specs: look-ups (BP.Optimize, quietly)
---------------------------------------------------------------------------

local STAGES = {
	{ key = "plan", label = "Your plan" },
	{ key = "now", label = "Your level" },
	{ key = "prebis", label = "Pre-raid 60" },
	{ key = "bis", label = "Raid 60" },
}
local looked = {} -- stage|class|spec -> plan (this session)
local failed = {} -- stage|class|spec -> why its run failed (not run again until asked)
local working, progressText = nil, nil

local function myClass() return select(2, UnitClass("player")) end
local function className(cls)
	return LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls] or cls
end
local function specName(spec)
	spec = tostring(spec or "")
	return (BP.SPEC_NAMES and BP.SPEC_NAMES[spec:lower()]) or (spec:gsub("^%l", string.upper))
end
local function lookupKey() return state.stage .. "|" .. tostring(state.class or "") .. "|" .. tostring(state.spec or "") end
local function lookingAtOther() return state.class ~= nil and state.class ~= myClass() end

-- A stage's settings over yours, for its run only: its target, raids on for
-- Raid 60, every source however long, no pins, stars, gold cap or session.
local function stageSettings(stage)
	local real = BP.Settings()
	local content = {}
	for k, v in pairs(real.content or {}) do content[k] = v end
	content.raids = (stage == "bis")
	return { targetMode = stage, target = false, content = content, effort = "high", slotEffort = {}, pins = {},
		useWishLists = false, session = false, goldBudget = false, minUpgrade = false }
end

-- The plan the tab shows now: yours, a look-up's, or nil while one works.
local function current()
	if state.stage == "plan" and not lookingAtOther() and not state.spec then return BP.LastPlan end
	local key = lookupKey()
	if looked[key] then return looked[key] end
	if failed[key] then return nil end
	if working ~= key then
		working, progressText = key, "Working out the lists…"
		BP.Optimize(function(f, msg)
			if working == key then progressText = string.format("Working out the lists… %d%%", math.floor((f or 0) * 100)); if V.ui then V.ui.empty:SetText(progressText) end end
		end, function(p, err)
			if p then looked[key] = p else failed[key] = tostring(err or "something went wrong") end
			if working == key then working = nil end
			V.Render()
		end, { quiet = true, anyArmor = true, classFile = state.class, spec = state.spec, settings = stageSettings(state.stage == "plan" and (BP.TargetMode()) or state.stage) })
	end
	return nil
end
V.Forget = function() looked = {}; failed = {} end

local function controls(p)
	ui.stages = {}
	local prev
	for i = #STAGES, 1, -1 do
		local st = STAGES[i]
		local b = K.pill(p, st.label, function() state.stage = st.key; failed[lookupKey()] = nil; V.Render() end)
		b:SetHeight(22); b:SetWidth(b.label:GetStringWidth() + 22)
		if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", -INSET, -INSET) end
		b.key = st.key
		ui.stages[st.key] = b
		prev = b
	end
	-- The class: yours, your characters', any.
	ui.class = K.pill(p, "Class", function(self)
		local items = { { text = className(myClass()) .. "  (you)", func = function() state.class, state.spec = nil, nil; V.Render() end } }
		local seen = { [myClass()] = true }
		for _, ch in ipairs(BP.Alts and BP.Alts.Characters and BP.Alts.Characters() or {}) do
			if not seen[ch.class] then
				seen[ch.class] = true
				local cls = ch.class
				items[#items + 1] = { text = className(cls) .. "  (" .. ch.name .. ")", func = function() state.class, state.spec = cls, nil; if state.stage == "plan" then state.stage = "prebis" end; V.Render() end }
			end
		end
		for _, cls in ipairs(BP.CLASSES) do
			if not seen[cls] then
				items[#items + 1] = { text = className(cls), func = function() state.class, state.spec = cls, nil; if state.stage == "plan" then state.stage = "prebis" end; V.Render() end }
			end
		end
		if BP.ShowMenu then BP.ShowMenu(self, items) end
	end)
	ui.class:SetHeight(22)
	ui.class:SetPoint("TOPRIGHT", -INSET, -INSET - 28)
	ui.specs = {}
end

-- The spec pills for the class shown, left of the class pill.
local function specPills(p)
	local cls = state.class or myClass()
	local FLB = BP.FLB and BP.FLB()
	local ok, specs = false, nil
	if FLB and FLB.GetSpecs then ok, specs = pcall(FLB.GetSpecs, cls) end
	specs = ok and type(specs) == "table" and specs or {}
	for _, b in ipairs(ui.specs) do b:Hide() end
	local prev = ui.class
	for i = #specs, 1, -1 do
		local sp = specs[i]
		local key = type(sp) == "table" and (sp.key or sp.spec) or sp
		local b = ui.specs[i]
		if not b then
			b = K.pill(p, "", function(self) state.spec = self.spec; if state.stage == "plan" then state.stage = "prebis" end; V.Render() end)
			b:SetHeight(22)
			ui.specs[i] = b
		end
		b.spec = key
		b.label:SetText(specName(key))
		b:SetWidth(b.label:GetStringWidth() + 22)
		b:ClearAllPoints(); b:SetPoint("RIGHT", prev, "LEFT", -4, 0)
		b:SetOn(state.spec ~= nil and tostring(state.spec):lower() == tostring(key):lower())
		-- Your active talents' spec: a dot after its name.
		local active = not state.class or state.class == myClass()
		local act = active and BP.ActiveSpec and BP.ActiveSpec()
		if act and act == tostring(key):lower() then
			b.label:SetText(specName(key) .. " " .. K.colored("success", "•"))
			b:SetWidth(b.label:GetStringWidth() + 22)
		end
		b:Show()
		prev = b
	end
end

function V.Build(p)
	K = BP.UIKit
	page = p
	ui = { rows = {} }
	V.ui = ui
	ui.title = K.text(p, "display", "text")
	ui.title:SetPoint("TOPLEFT", INSET, -INSET)
	ui.title:SetText("Best in slot")
	ui.sub = K.text(p, "small", "textDim")
	ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
	ui.note = K.text(p, "small", "warning")
	ui.note:SetPoint("TOPLEFT", ui.sub, "BOTTOMLEFT", 0, -4)
	ui.note:SetPoint("RIGHT", p, "RIGHT", -360, 0) -- (clear of the spec and class buttons)
	ui.legend = K.text(p, "small", "textMuted")
	ui.legend:SetPoint("BOTTOMLEFT", INSET, 6)
	controls(p)
	ui.empty = K.text(p, "body", "textMuted", "CENTER")
	ui.empty:SetPoint("CENTER")
	ui.empty:SetWordWrap(true); ui.empty:SetWidth(420)
	ui.doll = CreateFrame("Frame", nil, p)
	ui.doll:SetPoint("TOPLEFT", INSET, -78); ui.doll:SetPoint("BOTTOMRIGHT", -INSET, INSET + 14)
	for _, key in ipairs(LEFT) do local r = makeRow(ui.doll); layoutRow(r, -1); ui.rows[key] = r end
	for _, key in ipairs(RIGHT) do local r = makeRow(ui.doll); layoutRow(r, 1); ui.rows[key] = r end
	for _, key in ipairs(BOTTOM) do local r = makeRow(ui.doll); layoutRow(r, 1); ui.rows[key] = r end
	-- The middle: the chosen slot's list in words.
	local d = CreateFrame("Frame", nil, ui.doll)
	d.bg = K.tex(d, "BACKGROUND", "panelAlt"); d.bg:SetAllPoints(); d.bg:SetAlpha(0.6)
	-- Your race's backdrop from the game's Dressing Room (its four pieces,
	-- 318 by 383 as the Dressing Room lays them), faded behind the list.
	d.backdrop = CreateFrame("Frame", nil, d)
	d.backdrop:SetSize(318, 383)
	d.backdrop:SetPoint("CENTER")
	d.backdrop:SetAlpha(0.35)
	local PIECES = { { 256, 255, 0, 1, "TOPLEFT", 0, 0 }, { 62, 255, 0, 62 / 64, "TOPLEFT", 256, 0 },
		{ 256, 128, 0, 1, "TOPLEFT", 0, -255 }, { 62, 128, 0, 62 / 64, "TOPLEFT", 256, -255 } }
	d.backPieces = {}
	for i, pc in ipairs(PIECES) do
		local t = d.backdrop:CreateTexture(nil, "BACKGROUND", nil, 1)
		t:SetSize(pc[1], pc[2]); t:SetPoint(pc[5], pc[6], pc[7])
		t:SetTexCoord(pc[3], pc[4], 0, 1)
		d.backPieces[i] = t
	end
	-- Try on: your character in the stage's BiS, in the game's model frame.
	d.model = CreateFrame("DressUpModel", nil, d)
	d.model:SetPoint("TOPLEFT", 4, -40); d.model:SetPoint("BOTTOMRIGHT", -4, 4)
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
	d.model:Hide()
	d.try = K.pill(d, "Try on", function() state.tryOn = not state.tryOn; V.Render() end)
	d.try:SetHeight(22); d.try:SetPoint("TOPRIGHT", -8, -8)
	d.try.tooltip = function(tt)
		tt:AddLine("Try on")
		tt:AddLine("Your character wearing each slot's BiS on these lists. Drag to turn, scroll to zoom.", 0.7, 0.7, 0.7, true)
	end
	d.title = K.text(d, "label", "text"); d.title:SetPoint("TOPLEFT", 12, -10)
	d.sub = K.text(d, "small", "textMuted"); d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -3)
	d.lines = {}
	for i = 1, RANKS do
		local l = CreateFrame("Frame", nil, d)
		l:SetHeight(32)
		l.n = K.text(l, "label", "textMuted", "CENTER"); l.n:SetPoint("LEFT", 0, 0); l.n:SetWidth(30)
		l.name = K.text(l, "body", "text"); l.name:SetPoint("TOPLEFT", 34, -1); l.name:SetPoint("RIGHT", -60, 0)
		l.where = K.text(l, "small", "textMuted"); l.where:SetPoint("TOPLEFT", l.name, "BOTTOMLEFT", 0, -2); l.where:SetPoint("RIGHT", -8, 0)
		l.pct = K.text(l, "number", "textDim", "RIGHT"); l.pct:SetPoint("TOPRIGHT", -8, -1)
		d.lines[i] = l
	end
	-- Layers, back to front: the backdrop, the character, then the words and
	-- the button (a child frame draws over its parent's own text).
	local base = d:GetFrameLevel() or 1
	d.backdrop:SetFrameLevel(base + 1)
	d.model:SetFrameLevel(base + 2)
	d.front = CreateFrame("Frame", nil, d)
	d.front:SetAllPoints()
	d.front:SetFrameLevel(base + 4)
	d.title:SetParent(d.front); d.sub:SetParent(d.front)
	for _, l in ipairs(d.lines) do l:SetFrameLevel(base + 4) end
	d.try:SetFrameLevel(base + 5)
	ui.detail = d
	p:SetScript("OnSizeChanged", function() if p:IsShown() then V.Render() end end)
	-- Talents swapped: your own look-ups follow your new main spec.
	BP.On("SPEC", function()
		for k in pairs(looked) do if not k:find("|%u") then looked[k] = nil end end
		if page and page:IsShown() then V.Render() end
	end)
	-- A new plan: your own look-ups may have changed with it (spec lines, content).
	BP.On("PLAN", function()
		for k in pairs(looked) do if not k:find("|%u") then looked[k] = nil end end
		if page and page:IsShown() then V.Render() end
	end)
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
	local other = lookingAtOther()
	if other and state.stage == "plan" then state.stage = "prebis" end
	for k, b in pairs(ui.stages) do
		b:SetOn(k == state.stage)
		b:SetShown(k ~= "plan" or not other)
	end
	ui.class.label:SetText(className(state.class or myClass()) .. "  " .. BP.InlineIcon("chevron-down", 9, "textDim"))
	ui.class:SetWidth(ui.class.label:GetStringWidth() + 22)
	ui.class:SetOn(other)
	specPills(page)
	local plan = current()
	local any = false
	for _, e in ipairs(plan and plan.slots or {}) do if e.top and #e.top > 0 then any = true; break end end
	ui.doll:SetShown(any)
	ui.legend:SetShown(any)
	if not any then
		ui.sub:SetText("")
		ui.note:Hide()
		if working then ui.empty:SetText(progressText or "Working out the lists…")
		elseif state.stage == "plan" then
			ui.empty:SetText(plan and "This plan was made before BiS Path kept each slot's list. Optimize in the Plan tab once to fill it in, or pick a stage above."
				or "Optimize in the Plan tab, or pick a stage above: Your level, Pre-raid 60 or Raid 60.")
		elseif failed[lookupKey()] then
			ui.empty:SetText("Couldn't work out these lists: " .. failed[lookupKey()] .. "\nPick the stage again to retry.")
		else ui.empty:SetText("No lists for this one.") end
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
	local stageLabel = state.stage == "plan" and ("from your plan (" .. targetText(plan) .. ")") or targetText(plan)
	-- The spec's gear set: what "you wear" means here when it isn't on.
	wornFrom = nil
	local setNote = ""
	if not other and plan.spec and BP.GearSetSpecs then
		local gs = BP.GearSetSpecs()[tostring(plan.spec):lower()]
		if gs then
			if gs.equipped then setNote = "  ·  " .. K.colored("success", "wearing your " .. spec .. " set (" .. gs.name .. ")")
			else
				wornFrom = gs.items
				setNote = "  ·  " .. K.colored("textDim", "compared with your " .. spec .. " set (" .. gs.name .. ")")
			end
		end
	end
	ui.sub:SetText((other and (className(state.class) .. " · ") or "") .. spec .. "  ·  " .. stageLabel
		.. (other and K.colored("warning", "  ·  looked up: another class, by its weights") or "") .. setNote)
	ui.legend:SetText((other and "" or "What you wear, then ") .. K.colored("accent", "BiS") .. ", 2nd … 5th, outward"
		.. (other and "" or ("    " .. BP.InlineIcon("check", 11, "success") .. " yours    Right-click: pin")))
	local W = ui.doll:GetWidth() or 900
	ROW_H = math.max(50, math.min(64, math.floor(((ui.doll:GetHeight() or 400)) / #RIGHT)))
	-- Rows down each side; the weapons under the middle.
	local first
	local function draw(key, r, x, y, anchor)
		local e = entryFor(plan, key)
		local top, scores = listFor(plan, key)
		local w = not other and worn(key) or nil
		local otherWorn = not other and PAIR[key] and worn(PAIR[key]) or nil
		local wornRank
		for i, id in ipairs(top) do if id == w then wornRank = i end end
		r.slotKey = key
		r.worn.slotKey = key
		local shownRank, tied = tieRanks(scores, #top)
		fill(r.worn, w, nil, { wornRank = wornRank and shownRank[wornRank] })
		r.worn:SetShown(not other)
		-- Already wearing the slot's best, or the plan's pick for it: the slot in gold.
		local done = w ~= nil and ((wornRank and shownRank[wornRank] == 1) or (e and e.pick and e.pick.id == w)) or false
		if done then BP.Border(r.worn, 1, 0.82, 0, 1) end
		doneFrame(r.worn, done)
		r.done = done
		for i, b in ipairs(r.ranks) do
			local id = top[i]
			b.slotKey = key
			local pct = (scores[1] and scores[i] and scores[1] > 0) and scores[i] / scores[1] or nil
			fill(b, id, id and i or nil, { pct = pct, shown = id and shownRank[i] or nil, tied = id and tied[i] or nil, yours = not other and id and (id == w or (BP.Sets and BP.Sets.Have(id))) or false,
				pick = not other and id and e and e.pick and e.pick.id == id or false, alpha = 1 - (i - 1) * 0.08,
				-- Worse than what you wear, or worn in the pair's other slot: dimmed.
				dim = (wornRank and i > wornRank) or (id ~= nil and id == otherWorn), other = id ~= nil and id == otherWorn, lookup = other })
		end
		r.label:SetText(slotLabel(key))
		r.label:SetTextColor(BP.Color(r.done and "accent" or "textMuted"))
		r.wash:SetShown(state.slot == key)
		r:SetHeight(ROW_H - 2)
		r:ClearAllPoints(); r:SetPoint(anchor, ui.doll, "TOPLEFT", x, -y)
		r:Show()
		if not first and wornRank ~= 1 and #top > 0 then first = key end
	end
	for i, key in ipairs(LEFT) do draw(key, ui.rows[key], FAN_W + 4, (i - 1) * ROW_H, "TOPRIGHT") end
	for i, key in ipairs(RIGHT) do draw(key, ui.rows[key], W - FAN_W - 4, (i - 1) * ROW_H, "TOPLEFT") end
	local midX = FAN_W + 24
	local midW = W - 2 * (FAN_W + 24)
	local wy = #RIGHT * ROW_H - #BOTTOM * ROW_H
	-- Trying on: the model takes the middle's full height (a body is tall); the
	-- weapons it wears, so their rows step aside.
	local trying = state.tryOn and not other
	for i, key in ipairs(BOTTOM) do
		draw(key, ui.rows[key], midX + math.max(0, (midW - FAN_W) / 2), wy + (i - 1) * ROW_H, "TOPLEFT")
		ui.rows[key]:SetShown(not trying)
	end
	-- The middle: the chosen slot, else the first not at its best.
	if not (state.slot and ui.rows[state.slot]) then state.slot = first or "head" end
	for k, r in pairs(ui.rows) do r.wash:SetShown(k == state.slot) end
	local d = ui.detail
	d:ClearAllPoints()
	d:SetPoint("TOPLEFT", ui.doll, "TOPLEFT", midX, 0)
	local fullH = (ui.doll:GetHeight() or (#RIGHT * ROW_H)) - 4
	d:SetSize(math.max(200, midW), trying and math.max(240, fullH) or math.max(120, wy - 12))
	-- The backdrop: your race's Dressing Room scene, fit to the middle.
	local race = UnitRace and select(2, UnitRace("player"))
	if race and d.backRace ~= race then
		d.backRace = race
		for i, t in ipairs(d.backPieces) do t:SetTexture("Interface\\DressUpFrame\\DressUpBackground-" .. race .. i) end
	end
	d.backdrop:SetScale(math.max(0.3, math.min(1.4, (d:GetHeight() or 240) / 383, math.max(200, midW) / 318)))
	-- Try on (your own class only: it's your character): the model in place of the list.
	d.try:SetShown(not other)
	d.try.label:SetText(trying and "List" or "Try on")
	d.try:SetWidth(d.try.label:GetStringWidth() + 26)
	d.try:SetOn(trying)
	d.model:SetShown(trying)
	d.backdrop:SetAlpha(trying and 0.9 or 0.14) -- the scene behind the model; a hint behind the list
	if trying then
		d.model:SetUnit("player") -- (what you wear stays where a slot has no list)
		d.model:Frame()
		for _, en in ipairs(plan.slots or {}) do
			local id = en.top and en.top[1]
			if id then pcall(d.model.TryOn, d.model, "item:" .. id) end
		end
		d.title:SetText("Your character in this BiS  " .. K.colored("textMuted", "· " .. (state.stage == "plan" and "your plan" or targetText(plan))))
		d.sub:SetText("Each slot's BiS on these lists. Drag to turn, scroll to zoom.")
		for _, l in ipairs(d.lines) do l:Hide() end
		d:Show()
		return
	end
	local key = state.slot
	local e = entryFor(plan, key)
	local top, scores = listFor(plan, key)
	local w = not other and worn(key) or nil
	d.title:SetText((slotLabel(key)) .. "  " .. K.colored("textMuted", other and ("best for " .. className(state.class) .. ", " .. spec) or "best by your spec's score"))
	local wornRank
	local shownRank, tied = tieRanks(scores, #top)
	for i, id in ipairs(top) do if id == w then wornRank = i end end
	local function rankText(i) return (tied[i] and "=" or "") .. RANK_LABEL[shownRank[i] or i] end
	d.sub:SetText(other and "Looked up: not your class, so nothing of yours is marked" or w and ("You wear " .. K.itemName(w) .. (wornRank and K.colored("success", "  ·  your " .. rankText(wornRank)) or K.colored("textMuted", "  ·  not on the list")))
		or "Nothing worn")
	local y = 46
	for i, l in ipairs(d.lines) do
		local id = top[i]
		if id then
			l:ClearAllPoints(); l:SetPoint("TOPLEFT", 8, -y); l:SetPoint("RIGHT", d, "RIGHT", -4, 0)
			l.n:SetText(rankText(i))
			l.n:SetTextColor(BP.Color(shownRank[i] == 1 and "accent" or "textMuted"))
			local mine = not other and (id == w or (BP.Sets and BP.Sets.Have(id)))
			local r, g, b = K.itemColor(id)
			l.name:SetText(K.itemName(id) .. (mine and ("  " .. BP.InlineIcon("check", 11, "success")) or "")
				.. ((not other and e and e.pick and e.pick.id == id) and ("  " .. K.colored("accent", "your pick")) or ""))
			l.name:SetTextColor(r, g, b)
			l.where:SetText(whereText(id, 1)[1] or "")
			local pct = (scores[1] and scores[i] and scores[1] > 0) and scores[i] / scores[1] or nil
			l.pct:SetText(i == 1 and "" or (pct and string.format("%d%%", math.floor(pct * 100 + 0.5)) or ""))
			l:Show()
			y = y + 34
		else
			l:Hide()
		end
	end
	d:Show()
end
