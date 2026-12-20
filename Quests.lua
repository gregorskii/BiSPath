-- BiS Path's Quests tab: every quest whose reward beats what you wear (the
-- plan's BP.QuestUpgradesFrom, kept with the plan), each rated as the plan
-- rates a source: its time, its gold, a dungeon or an elite somewhere in its
-- chain, and how far along the chain you are. Guide me opens Polestar's
-- guide to just that quest and the chain before it, in a tab of its own: a
-- short path to follow instead of the whole route.
local _, ns = ...
local BP = ns.BP

local Q = {}
BP.QuestsView = Q

local K
local page, ui
local state = { sort = "gain", solo = false, free = false }
Q.state = state -- for tests

local INSET, ROW_H, ICON = 16, 64, 30

local function completed(id)
	if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
	local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
	return ok and v == true
end

-- A step behind you: handed in, or in your log with its objectives done.
local function stepDone(id)
	if not id then return false end
	if completed(id) then return true end
	local PC = Polestar and Polestar.Compat
	local ok, v = pcall(PC and PC.IsQuestComplete or function() end, id)
	return ok and v == true
end

-- What a quest asks of you, as chips: { text, tone } in order. A dungeon or
-- elite step you're past says nothing.
function Q.Chips(en)
	local chips = {}
	local function add(t, tone) chips[#chips + 1] = { text = t, tone = tone } end
	add(BP.EffortText(en.seconds), "textDim")
	if (en.gold or 0) > 0 then add(BP.Money(en.gold), "textDim") end
	if en.kind == "raids" then add("Raid", "danger")
	elseif en.dungeonStep and not stepDone(en.dungeonStep.id) then
		add("Dungeon: " .. tostring(en.dungeonStep.name) .. (en.dungeonStep.quest and (" (" .. en.dungeonStep.quest .. ")") or ""), "warning")
	elseif en.kind == "dungeons" then add("Dungeon", "warning") end
	if en.eliteStep and not stepDone(en.eliteId) then add("Elite: " .. (type(en.eliteStep) == "string" and en.eliteStep or "on the way"), "warning")
	elseif en.group and en.kind == "quests" then add("Group", "warning") end
	for _, n in ipairs(en.repNeeds or {}) do
		add((n.name or "Reputation") .. " " .. tostring(BP.STANDING and BP.STANDING[n.standing] or n.standing or ""), "textDim")
	end
	if en.keyNeed then add("Key: " .. tostring(en.keyNeed.name), "warning") end
	-- An escort or event: its NPC may be out with another group (wait for the respawn).
	if en.escortStep and not stepDone(en.escortId) then
		add("Escort: " .. (type(en.escortStep) == "string" and en.escortStep or "on the way") .. ", may be busy", "warning")
	end
	-- A step's item comes from nowhere the data knows: the time is a guess.
	-- (Muted: a caveat on the time, not a warning; it was on most cards.)
	if en.rough then add((type(en.rough) == "string" and en.rough or "a step's item") .. ": source unknown, time a guess", "textMuted") end
	if Q.Solo(en) then add("Solo", "success") end
	return chips
end

-- No dungeon, raid, elite or group anywhere in the chain.
function Q.Solo(en)
	return en.kind == "quests" and not en.group and not en.dungeonStep and not en.eliteStep and not en.keyNeed and not en.rough
end

-- The list as shown: filtered, then sorted. gain: the best reward's gain;
-- quick: least time; hour: gain per hour.
function Q.List(quests)
	local out = {}
	for _, en in ipairs(quests or {}) do
		if (not state.solo or Q.Solo(en)) and (not state.free or (en.gold or 0) == 0) and not completed(en.quest) then
			out[#out + 1] = en
		end
	end
	local function perHour(en) return (en.gain or 0) / math.max(en.seconds or 0, 300) end
	table.sort(out, function(a, b)
		local ka, kb
		if state.sort == "quick" then ka, kb = -(a.seconds or 0), -(b.seconds or 0)
		elseif state.sort == "hour" then ka, kb = perHour(a), perHour(b)
		else ka, kb = a.gain or 0, b.gain or 0 end
		if ka ~= kb then return ka > kb end
		return (a.quest or 0) < (b.quest or 0)
	end)
	return out
end

-- Where a quest's chain goes next: { chain (BP.ChainSteps), id, title,
-- state ("log": in your log; else to take), stop (its giver: name, map), inst
-- (the dungeon that step is done in, or nil: the open world) }.
function Q.Next(en)
	local chain = BP.ChainSteps and BP.ChainSteps(en.quest, "next") or nil
	local nx = { chain = chain }
	local step = chain and chain.total > 1 and not chain.finished and chain.steps[chain.step or 0]
	if step then
		nx.id, nx.title, nx.state, nx.stop = step.id, step.title, step.state, step.stop
	else
		nx.id, nx.title = en.quest, en.title
		local PC = Polestar and Polestar.Compat
		local ok, on = pcall(PC and PC.IsOnQuest or function() end, en.quest)
		nx.state = (ok and on) and "log" or "open"
		-- Its giver (or, held, where it's handed in), as a chain's next step has.
		if BP.StopFor and nx.state ~= "log" then
			local okS, stop = pcall(BP.StopFor, en.quest, nx.state)
			if okS then nx.stop = stop end
		end
	end
	nx.inst = BP.StepDungeon and BP.StepDungeon(nx.id) or nil
	-- Picked up inside (a giver in there, or a book that drops in there):
	-- nothing to take before you go.
	local C = Polestar and Polestar.Codex
	local q = nx.inst and C and C.Quest and C.Quest(nx.id)
	local st = q and type(q.start) == "table" and q.start or nil
	if st then
		local npcs = type(st.npc) == "table" and st.npc or {}
		if #npcs == 0 and type(st.item) == "table" and #st.item > 0 then nx.inside = "drop" end
		local all = #npcs > 0
		for _, id in ipairs(npcs) do
			local npc = C.Npc and C.Npc(id)
			if not (npc and npc.instance) then all = false end
		end
		if all then nx.inside = "giver" end
	end
	return nx
end

-- The list in sections: the open world (the next step needs no dungeon: do
-- it now), then each dungeon whose quests you'd pick up before going in,
-- the one with the biggest upgrade first. -> { { kind = "head", text, sub,
-- count } | { kind = "row", en, nx } }
function Q.Sections(list)
	local open, byInst, insts = {}, {}, {}
	for _, en in ipairs(list) do
		local nx = Q.Next(en)
		if nx.inst then
			local k = nx.inst.key or nx.inst.name
			if not byInst[k] then byInst[k] = { inst = nx.inst, rows = {} }; insts[#insts + 1] = byInst[k] end
			local g = byInst[k].rows
			g[#g + 1] = { kind = "row", en = en, nx = nx }
		else
			open[#open + 1] = { kind = "row", en = en, nx = nx }
		end
	end
	local out = {}
	if #open > 0 then
		out[#out + 1] = { kind = "head", text = "Open world", sub = "the next step needs no dungeon: do these now", count = #open }
		for _, r in ipairs(open) do out[#out + 1] = r end
	end
	for _, g in ipairs(insts) do
		local ready = 0
		for _, r in ipairs(g.rows) do if r.nx.state == "log" or r.nx.inside then ready = ready + 1 end end
		out[#out + 1] = { kind = "head", text = "In " .. tostring(g.inst.name),
			sub = string.format("pick these up before you go in  ·  %d of %d ready", ready, #g.rows), count = #g.rows }
		for _, r in ipairs(g.rows) do out[#out + 1] = r end
	end
	return out
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function makeIcon(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(ICON, ICON)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1); b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b:SetScript("OnEnter", function(self)
		if not self.item then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.item)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("BiS Path: " .. (self.slot or "") .. "  ·  +" .. string.format("%.1f", self.gain or 0)
			.. (self.gainPct and string.format(" (%d%%)", math.floor(self.gainPct + 0.5)) or ""), BP.Color("accent"))
		if self.choice then GameTooltip:AddLine("One of the quest's rewards: you take one.", 0.7, 0.7, 0.7, true) end
		local note = BP.UnscoredNote and BP.UnscoredNote(self.item)
		if note then local wr, wg, wb = BP.Color("warning"); GameTooltip:AddLine(note, wr, wg, wb, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function makeRow(parent)
	local r = CreateFrame("Frame", nil, parent)
	r:SetHeight(ROW_H - 6)
	r.bg = K.tex(r, "BACKGROUND", "panelAlt"); r.bg:SetAllPoints(); r.bg:SetAlpha(0.7)
	r.icons = {}
	for i = 1, 3 do
		local b = makeIcon(r)
		b:SetPoint("LEFT", 10 + (i - 1) * (ICON + 4), 0)
		r.icons[i] = b
	end
	r.title = K.text(r, "label", "text")
	r.title:SetPoint("TOPLEFT", 10 + 3 * (ICON + 4) + 6, -8)
	r.prog = K.text(r, "small", "textMuted")
	r.prog:SetPoint("LEFT", r.title, "RIGHT", 10, 0)
	r.items = K.text(r, "small", "textMuted")
	r.items:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
	r.items:SetPoint("RIGHT", r, "RIGHT", -110, 0)
	r.chips = K.text(r, "small", "textDim")
	r.chips:SetPoint("TOPLEFT", r.items, "BOTTOMLEFT", 0, -3)
	r.chips:SetPoint("RIGHT", r, "RIGHT", -110, 0)
	-- The chain done so far: a hairline along the foot of the row.
	r.barBg = K.tex(r, "ARTWORK", "text"); r.barBg:SetAlpha(0.06); r.barBg:SetHeight(2)
	r.barBg:SetPoint("BOTTOMLEFT"); r.barBg:SetPoint("BOTTOMRIGHT")
	r.bar = K.tex(r, "OVERLAY", "accent"); r.bar:SetHeight(2); r.bar:SetPoint("BOTTOMLEFT")
	r.guide = K.pill(r, "Guide me", function(self)
		local L = Polestar and Polestar.Lookup
		if not (L and L.Guide and self.quest) then BP.Print("Polestar's guides are not there.") return end
		if InCombatLockdown and InCombatLockdown() then BP.Print("Not in combat: try again once you are out of it.") return end
		local ok, gid = pcall(L.Guide, "quest", self.quest)
		if not (ok and gid) then BP.Print("Polestar has no guide for this quest.") end
	end)
	r.guide:SetPoint("RIGHT", -10, 0)
	r.guide.tooltip = function(tt)
		tt:AddLine("Guide me")
		tt:AddLine("Polestar's guide to this quest and the chain before it, in a tab of its own.", 0.7, 0.7, 0.7, true)
	end
	return r
end

local HEAD_H = 34
local function makeHead(parent)
	local h = CreateFrame("Frame", nil, parent)
	h:SetHeight(HEAD_H - 6)
	h.label = K.text(h, "heading", "text")
	h.label:SetPoint("BOTTOMLEFT", 2, 4)
	h.sub = K.text(h, "small", "textMuted")
	h.sub:SetPoint("BOTTOMLEFT", h.label, "BOTTOMRIGHT", 10, 1)
	h.rule = K.tex(h, "ARTWORK", "accent"); h.rule:SetHeight(1); h.rule:SetAlpha(0.35)
	h.rule:SetPoint("BOTTOMLEFT"); h.rule:SetPoint("BOTTOMRIGHT")
	return h
end

local function fillRow(r, en, nx)
	for i, b in ipairs(r.icons) do
		local it = en.items[i]
		b.item, b.slot, b.gain, b.gainPct, b.choice = it and it.id, it and it.slot, it and it.gain, it and it.gainPct, #en.items > 1
		if it then
			b.icon:SetTexture(K.itemIcon(it.id))
			local cr, cg, cb = K.itemColor(it.id)
			BP.Border(b, cr, cg, cb, 0.85)
			b:Show()
		else
			b:Hide()
		end
	end
	r.title:SetText(en.title or ("Quest " .. tostring(en.quest)))
	local names = {}
	for i, it in ipairs(en.items) do
		if i > 3 then break end
		names[#names + 1] = K.itemName(it.id) .. "  " .. K.colored("textDim", (it.slot or "") .. " +" .. string.format("%.1f", it.gain or 0))
	end
	r.items:SetText(table.concat(names, K.colored("textMuted", "   or   ")))
	local bits = {}
	for _, c in ipairs(Q.Chips(en)) do bits[#bits + 1] = K.colored(c.tone, c.text) end
	r.chips:SetText(table.concat(bits, K.colored("textMuted", "  ·  ")))
	-- The chain, as the Checklist shows it (Polestar's ChainProgress): a mark
	-- per quest, done ticked, the next one lit.
	nx = nx or Q.Next(en)
	local chain = nx.chain
	local w = (r:GetWidth() or 0)
	-- The next step: before a dungeon, whether you hold it and where to take it.
	local nextText
	if nx.inst then
		if nx.state == "log" then
			nextText = K.colored("success", nx.title .. " is in your log") .. K.colored("textDim", ": ready for " .. tostring(nx.inst.name))
		elseif nx.inside then
			nextText = K.colored("textDim", tostring(nx.title) .. (nx.inside == "drop" and " starts from a drop inside" or " is given inside"))
		else
			local from = nx.stop and BP.StopText and BP.StopText(nx.stop) or nil
			nextText = K.colored("warning", "Take " .. tostring(nx.title)) .. (from and K.colored("textDim", " " .. from) or "") .. K.colored("textDim", " before you go in")
		end
	elseif chain and chain.total > 1 and not chain.finished then
		nextText = K.colored("textDim", "next: " .. tostring(nx.title))
	end
	if chain and chain.total > 1 then
		-- A mark a quest while they fit; a long chain (Tier 0.5's 29) has the bar.
		r.prog:SetText((chain.total <= 12 and (BP.ChainPips(chain) .. "  ") or "") .. string.format("%d of %d done", chain.done, chain.total)
			.. (nextText and ("  ·  " .. nextText) or ""))
		r.bar:SetWidth(math.max(1, w * chain.done / chain.total)); r.bar:Show()
	else
		r.prog:SetText(nextText or ""); r.bar:Hide()
	end
	r.guide.quest = en.quest
	r:Show()
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

function Q.Build(p)
	K = BP.UIKit
	page = p
	ui = { rows = {} }
	Q.ui = ui
	ui.title = K.text(p, "display", "text")
	ui.title:SetPoint("TOPLEFT", INSET, -INSET)
	ui.title:SetText("Quests with items you need")
	ui.sub = K.text(p, "small", "textDim")
	ui.sub:SetPoint("TOPLEFT", ui.title, "BOTTOMLEFT", 0, -4)
	-- Sort, then the filters, along the top right.
	ui.pills = {}
	local x = -INSET
	local defs = {
		{ key = "free", label = "No gold", tip = "Only quests that cost no gold." },
		{ key = "solo", label = "Solo", tip = "No dungeon, raid, elite or group anywhere in the chain." },
		{ key = "hour", label = "Gain per hour", sort = true, tip = "The best reward's gain for each hour the chain takes." },
		{ key = "quick", label = "Quickest", sort = true, tip = "Least time first." },
		{ key = "gain", label = "Most gain", sort = true, tip = "The biggest upgrade first." },
	}
	for _, d in ipairs(defs) do
		local b = K.pill(p, d.label, function()
			if d.sort then state.sort = d.key else state[d.key] = not state[d.key] end
			Q.Render()
		end)
		b:SetHeight(22)
		b:SetPoint("TOPRIGHT", x, -INSET)
		b.tooltip = function(tt) tt:AddLine(d.label); tt:AddLine(d.tip, 0.7, 0.7, 0.7, true) end
		b.def = d
		x = x - b:GetWidth() - (d.key == "solo" and 14 or 4)
		ui.pills[#ui.pills + 1] = b
	end
	ui.empty = K.text(p, "body", "textMuted", "CENTER")
	ui.empty:SetPoint("CENTER")
	ui.empty:SetWordWrap(true); ui.empty:SetWidth(440)
	ui.scroll = K.scrollArea(p)
	ui.scroll:SetPoint("TOPLEFT", INSET, -64)
	ui.scroll:SetPoint("BOTTOMRIGHT", -INSET, INSET)
	p:SetScript("OnSizeChanged", function() if p:IsShown() then Q.Render() end end)
	BP.On("PLAN", function() if page and page:IsShown() then Q.Render() end end)
	-- A quest handed in or taken: the chains' progress moves.
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED" }) do pcall(f.RegisterEvent, f, e) end
	f:SetScript("OnEvent", function()
		if page and page:IsShown() and C_Timer then C_Timer.After(0.5, Q.Render) end
	end)
end

function Q.Render()
	if not (page and page:IsShown()) then return end
	for _, b in ipairs(ui.pills) do
		local d = b.def
		b:SetOn(d.sort and state.sort == d.key or (not d.sort and state[d.key]) or false)
	end
	local plan = BP.LastPlan
	local all = plan and plan.quests
	local list = Q.List(all)
	for _, r in ipairs(ui.rows) do r:Hide() end
	if not plan then
		ui.sub:SetText("")
		ui.empty:SetText("Optimize in the Plan tab: the quests whose rewards beat what you wear show up here.")
		ui.empty:Show()
		return
	end
	if not all then
		ui.sub:SetText("")
		ui.empty:SetText("This plan was made before BiS Path listed quests. Optimize in the Plan tab once to fill this in.")
		ui.empty:Show()
		return
	end
	local solo = 0
	for _, en in ipairs(all) do if Q.Solo(en) then solo = solo + 1 end end
	ui.sub:SetText(string.format("%d quests with an upgrade for you  ·  %d of them solo  ·  from your plan", #all, solo))
	if #list == 0 then
		ui.empty:SetText(#all == 0 and "No quest reward beats what you wear right now." or "No quest fits these filters.")
		ui.empty:Show()
		return
	end
	ui.empty:Hide()
	local child = ui.scroll.child
	local w = ui.scroll:GetWidth() or 600
	child:SetWidth(w)
	ui.heads = ui.heads or {}
	for _, h in ipairs(ui.heads) do h:Hide() end
	local y, ri, hi = 0, 0, 0
	for _, item in ipairs(Q.Sections(list)) do
		if item.kind == "head" then
			hi = hi + 1
			local h = ui.heads[hi]
			if not h then h = makeHead(child); ui.heads[hi] = h end
			h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetWidth(w - 8)
			h.label:SetText(item.text)
			h.sub:SetText(item.sub or "")
			h:Show()
			y = y + HEAD_H
		else
			ri = ri + 1
			local r = ui.rows[ri]
			if not r then r = makeRow(child); ui.rows[ri] = r end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -y)
			r:SetWidth(w - 8)
			fillRow(r, item.en, item.nx)
			y = y + ROW_H
		end
	end
	child:SetHeight(y)
	ui.scroll:UpdateThumb()
end
