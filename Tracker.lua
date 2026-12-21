-- The tracker: a small window on screen, like Polestar's, saying what you are
-- after and what to do now. It follows the plan in value order (the route's
-- order): the current pick with its source and the next thing to do, then the
-- picks still to get, ticked off as they reach your bags or you equip them.
-- Collapsed, it is one bar: the current pick and the progress.
--
-- BP.Tracker.Show() / Hide() / Toggle() / Refresh(); BP.NowText(entry)

local _, ns = ...
local BP = ns.BP
local K -- BP.UIKit, set once UI.lua has loaded

local T = {}
BP.Tracker = T

local WIDTH = 270
local LIST_MAX = 6
local TABS_H = 28 -- the Plan | Here strip under the bar
local frame
local owned = {} -- itemId -> true once seen in your bags or equipped (for the "Got it" line)
local ready = {}  -- craft pick -> true once every reagent is in your bags (for its line in chat)

---------------------------------------------------------------------------
-- What the plan is after, and what to do now
---------------------------------------------------------------------------

local function codex() return Polestar and Polestar.Codex end

local function have(id)
	if IsEquippedItem and IsEquippedItem(id) then return true end
	local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
	return n > 0
end

-- The plan's picks still worth getting, in value order (the route's order).
local function picks()
	local plan = BP.LastPlan
	local out = {}
	for _, e in ipairs(plan and plan.slots or {}) do
		if e.pick and e.src and not e.have and not e.small and (not plan.limited or e.inSession) then out[#out + 1] = e end
	end
	table.sort(out, function(a, b) return (a.order or 999) < (b.order or 999) end)
	return out
end

-- A craft pick's reagents against your bags: { "Runecloth 4/6", ... } (the
-- ones still short, three at most) and how many are short; nil when
-- Polestar's profession guides don't list them.
function T.ReagentState(e)
	local row = e and e.src and e.src.row
	if not (row and row.type == "craft" and BP.Reagents) then return nil end
	local reag = BP.Reagents(e.pick.id, row.src and row.src.spell)
	if not (reag and reag[1]) then return nil end
	local bits, short = {}, 0
	for _, r in ipairs(reag) do
		local n = BP.Have and BP.Have(r.item) or 0
		local need = r.count or 1
		if n < need then
			short = short + 1
			if #bits < 3 then
				local name = r.name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(r.item)) or ("item " .. r.item)
				bits[#bits + 1] = name .. " " .. math.min(n, need) .. "/" .. need
			end
		end
	end
	return bits, short
end

-- The level a quest pick's reward quest goes grey at, when that is close
-- (BP.LAST_CHANCE levels): after it, Polestar stops offering the quest.
function T.GreyAt(e)
	local row = e and e.src and e.src.row
	local q = row and row.type == "quest" and row.src and row.src.quest
	local C = codex()
	local rec = q and C and C.Quest(q)
	local lv = UnitLevel("player") or 1
	local at = rec and BP.GreyAt and BP.GreyAt(rec.level, lv)
	if at and at - lv <= (BP.LAST_CHANCE or 2) then return at end
end

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- One line: what to do now for this pick.
function BP.NowText(e)
	local src = e and e.src
	if not src then return "" end
	-- A Faire pick: its window first, in its last days "ride there now".
	local Ev = BP.Events
	if Ev and Ev.IsFaire(e) then
		local f = Ev.Faire()
		if f and f.soon then
			return "|c" .. BP.Hex("warning") .. (Ev.FaireTag()) .. ":|r ride to " .. (f.place or "the Faire") .. " now"
		elseif f and not f.open then
			return "The Faire is closed: back " .. (select(1, Ev.FaireTag()):gsub("^Faire ", ""))
		end
	end
	local row = src.row or {}
	-- A standing the chain still wants comes first.
	local G = BP.RepGates
	for _, need in ipairs(src.repNeeds or {}) do
		if G and need.faction then
			if G.Gap(need.faction, need.standing) > 0 then return "Reach " .. G.NeedText(need) end
		elseif (BP.Standing and BP.Standing(need.faction) or 0) < need.standing then
			return "Reach " .. (STANDING[need.standing] or "?") .. " with " .. need.name
		end
	end
	local C, L = codex(), Polestar and Polestar.Lookup
	if row.type == "quest" and row.src and row.src.quest then
		local ok, prog = false, nil
		if L and L.ChainProgress then ok, prog = pcall(L.ChainProgress, row.src.quest) end
		local q = ok and prog and prog.quests and prog.quests[prog.step]
		local rq = C and C.Quest(row.src.quest)
		local rewardTitle = rq and rq.title or "the quest"
		if not q then
			-- No chain answer from Polestar right now: no guessing at a step.
			if ok and prog == nil then
				-- A quest on its own (no chain): take it, unless it is in the log.
				local K2 = Polestar and Polestar.Compat
				local onIt = K2 and K2.IsOnQuest and K2.IsOnQuest(row.src.quest)
				if onIt then
					local done = K2.IsQuestComplete and K2.IsQuestComplete(row.src.quest)
					return (done and "Hand in " or "Do ") .. rewardTitle
				end
				local giver = rq and rq.start and rq.start.npc and rq.start.npc[1]
				return "Take " .. rewardTitle .. (giver and K and (" from " .. K.npcName(giver)) or "")
			end
			return rewardTitle .. " chain: see Details"
		end
		local id, title = q.id, q.title or "the quest"
		local stepText = (prog.total and prog.total > 1) and string.format("  ·  step %d of %d", math.min(prog.step or 1, prog.total), prog.total) or ""
		if q.state == "log" then
			local K2 = Polestar and Polestar.Compat
			local done = K2 and K2.IsQuestComplete and K2.IsQuestComplete(id)
			return (done and "Hand in " or "Do ") .. title .. stepText
		elseif q.state == "later" then
			return title .. (q.why and (": " .. q.why) or ": not yet") .. stepText
		end
		local cq = C and C.Quest(id)
		local giver = cq and cq.start and cq.start.npc and cq.start.npc[1]
		return "Take " .. title .. (giver and K and (" from " .. K.npcName(giver)) or "") .. stepText
	elseif row.type == "drop" then
		local chance = row.chance or (row.src and row.src.chance)
		local where = row.instance and C and C.Instance(row.instance)
		local who = row.label or "the boss"
		return (where and ("Run " .. where.name .. ": ") or "Farm ") .. who .. (chance and string.format(" (%.0f%%)", chance) or "")
	elseif row.type == "vendor" or row.type == "rep" then
		return "Buy from " .. (row.label or "the vendor") .. (row.zone and (", " .. row.zone) or "")
	elseif row.type == "craft" then
		local text = "Craft it" .. (row.label and (": " .. row.label) or "")
		local bits, short = T.ReagentState(e)
		if bits and short == 0 then return text .. "  ·  every reagent in your bags" end
		if bits then return text .. "  ·  " .. table.concat(bits, ", ") end
		return text
	elseif row.type == "pvp" then
		return "PvP rank " .. tostring(src.rank or "?") .. ", then buy it"
	elseif row.type == "object" then
		return "Loot " .. (row.label or "it") .. (row.zone and (", " .. row.zone) or "")
	end
	return K and K.sourceText(src) or ""
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- A tooltip beside the tracker, on the side with more screen: anchored to a
-- row's own side, the game pushes it back on screen over the list when the
-- tracker sits at an edge, and the list can't be clicked under it.
function T.Tip(owner)
	local f = frame
	local fs = f and f.GetEffectiveScale and f:GetEffectiveScale()
	local us = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
	local l, r, oL, oR = f and f:GetLeft(), f and f:GetRight(), owner:GetLeft(), owner:GetRight()
	local sw = UIParent and UIParent.GetWidth and UIParent:GetWidth()
	if not (fs and us and l and r and oL and oR and sw and sw > 0) then
		GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_NONE")
	GameTooltip:ClearAllPoints()
	local roomRight, roomLeft = sw * us - r * fs, l * fs
	if roomRight >= roomLeft then
		GameTooltip:SetPoint("TOPLEFT", owner, "TOPRIGHT", r - oR + 6, 0)
	else
		GameTooltip:SetPoint("TOPRIGHT", owner, "TOPLEFT", l - oL - 6, 0)
	end
end

local function save()
	local db = BP.Account()
	db.tracker = db.tracker or {}
	return db.tracker
end

-- Polestar's guide-window grid: glyphs in a gutter at 14, text on the 39
-- edge, 24px rows, 28px list headers with a hairline under them.
local INSET, GUTTER, TEXT_X, ROW_H, HEAD_H = 14, 14, 39, 24, 28
-- A wash (hover, selected, divider): BiS Path's own (Core.lua).
local function wash(t, name) return BP.Wash(t, name) end
T.Wash = wash
-- An item's quality colour, lifted until it reads on the window.
local function itemColor(id) return BP.Legible(K.itemColor(id)) end
-- What you do to get a pick, as Polestar's verb glyph.
local VERB = { quests = "accept", dungeons = "dungeon", raids = "dungeon", crafting = "craft", vendors = "buy",
	farming = "collect", pvp = "kill", faire = "buy", auction = "buy", reputation = "rep" }
local function verbGlyph(kind) return K.MEDIA .. "icon-" .. (VERB[kind] or "note") end

-- The night-sky band behind the bar and the tabs (BiS Path's own), its stars cropped to the size shown, never stretched; mirrored
-- when the tracker opens up and the bar sits at its foot.
local function placeBand()
	local b = frame and frame.band
	if not b then return end
	local h = 28 + T.TabsHeight()
	b:ClearAllPoints()
	if frame.flipped then b:SetPoint("BOTTOMLEFT"); b:SetPoint("BOTTOMRIGHT")
	else b:SetPoint("TOPLEFT"); b:SetPoint("TOPRIGHT") end
	b:SetHeight(h)
	local l, r, t, btm = BP.BandCoords(frame:GetWidth() or WIDTH, h)
	if frame.flipped then b:SetTexCoord(l, r, btm, t) else b:SetTexCoord(l, r, t, btm) end
end

local function build()
	K = BP.UIKit
	frame = CreateFrame("Frame", "BiSPathTracker", UIParent)
	frame:SetSize(save().w or WIDTH, 30)
	-- Sized from the corner grip: the width, and the tallest it grows (its
	-- height follows what it shows, up to that, then it scrolls). A drag that
	-- leaves the height alone only sets the width; right-click the grip for
	-- the automatic height again.
	frame.grip = BP.MakeResizable(frame, 230, 28, 560, 900, function(w, h)
		T.Sized(w, h, frame.preH)
		frame.preH = nil
	end)
	frame.grip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	frame.grip:HookScript("OnMouseDown", function(_, button)
		if button == "RightButton" then frame:StopMovingOrSizing(); return end
		frame.preH = frame:GetHeight()
	end)
	frame.grip:HookScript("OnMouseUp", function(_, button)
		if button == "RightButton" then frame.preH = nil; T.AutoHeight() end
	end)
	frame.grip:HookScript("OnEnter", function(self)
		T.Tip(self)
		GameTooltip:AddLine("Drag: width, and the tallest it grows", 1, 1, 1)
		GameTooltip:AddLine(save().maxBody and "Right-click: automatic height" or "Its height follows what it shows", 0.7, 0.7, 0.7)
		GameTooltip:Show()
	end)
	frame.grip:HookScript("OnLeave", function() GameTooltip:Hide() end)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	-- Held by its top-left corner, so Details and the lists grow it downward
	-- (held by its middle, it grew up as well). Older saves are moved over to
	-- the corner the first time it shows.
	local pos = save()
	if pos.point then frame:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
	else frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -220) end
	frame:HookScript("OnShow", function()
		if save().point ~= "TOPLEFT" and C_Timer and C_Timer.After then C_Timer.After(0, T.PinTop) end
	end)

	local bg = K.tex(frame, "BACKGROUND", "bg")
	bg:SetAllPoints()
	bg:SetAlpha(1) -- solid: the quest tracker under it showed through
	BP.Border(frame, 1, 1, 1, 0.12)

	-- The bar: star, the current pick, progress, collapse, close.
	frame.band = BP.Band(frame, "BACKGROUND", 1)
	local bar = CreateFrame("Button", nil, frame)
	bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(28)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		T.PinTop()
	end)
	-- A click on the bar folds the tracker to it, or opens it again (the
	-- window has its own button, next to the fold's).
	bar:SetScript("OnClick", function() T.ToggleCollapsed() end)
	local star = bar:CreateTexture(nil, "ARTWORK")
	star:SetSize(14, 14)
	star:SetPoint("LEFT", INSET, 0)
	star:SetTexture(K.MEDIA .. "star")
	star:SetVertexColor(BP.Color("accent"))
	frame.title = K.text(bar, "label", "text")
	frame.title:SetPoint("LEFT", star, "RIGHT", 8, 0)
	frame.title:SetPoint("RIGHT", -106, 0)
	frame.progress = K.text(bar, "number", "textMuted", "RIGHT")
	frame.progress:SetPoint("RIGHT", -72, 0)
	local function iconButton(name, x, onClick, tip)
		local b = CreateFrame("Button", nil, bar)
		b:SetSize(20, 20)
		b:SetPoint("RIGHT", x, 0)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(11, 11)
		b.icon:SetPoint("CENTER")
		b.icon:SetTexture(K.MEDIA .. name)
		b.icon:SetVertexColor(BP.Color("textDim"))
		b:SetScript("OnEnter", function(self)
			self.icon:SetVertexColor(BP.Color("text"))
			GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(tip); GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textDim")); GameTooltip:Hide() end)
		b:SetScript("OnClick", onClick)
		return b
	end
	frame.fold = iconButton("chevron-up", -26, function() T.ToggleCollapsed() end, "Fold or open the tracker (or click its bar)")
	frame.openApp = iconButton("window", -48, function() BP.Toggle(BP.Settings().lastTab or "plan") end, "Open BiS Path")
	iconButton("close", -4, function() T.Hide(); BP.Print("Tracker hidden: /bpath tracker shows it again.") end, "Hide the tracker")
	frame.bar = bar

	-- The body: the current pick, what to do now, actions, the picks still to get.
	-- The body fills the window under the bar: a frame with no height draws nothing.
	-- Inside a scroll area: past a third of the screen's height it scrolls
	-- (the mouse wheel) instead of growing down the screen.
	-- Two tabs: Plan (the current pick and the ones after it) and Here (the
	-- zone's quests, or every drop for you in a dungeon, boss by boss).
	local tabs = CreateFrame("Frame", nil, frame)
	tabs:SetHeight(TABS_H)
	tabs:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0); tabs:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
	local rule = wash(tabs:CreateTexture(nil, "ARTWORK"), "divider")
	rule:SetHeight(1)
	rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT")
	frame.tabs = tabs
	frame.tabButtons = {}
	local prevTab
	for _, key in ipairs({ "plan", "here" }) do
		-- A guide-window tab: Small label, 12px each side; the active one on
		-- the hover wash over a 2px accent underline.
		local b = CreateFrame("Button", nil, tabs)
		b:SetHeight(TABS_H)
		b.bg = wash(b:CreateTexture(nil, "BACKGROUND"), "hover")
		b.bg:SetAllPoints()
		b.label = K.text(b, "small", "textMuted", "CENTER")
		b.label:SetPoint("CENTER", 0, 0)
		b.line = K.tex(b, "OVERLAY", "accent")
		b.line:SetHeight(2)
		b.line:SetPoint("BOTTOMLEFT", 0, 0); b.line:SetPoint("BOTTOMRIGHT", 0, 0)
		if prevTab then b:SetPoint("LEFT", prevTab, "RIGHT", 4, 0) else b:SetPoint("LEFT", tabs, "LEFT", 6, 0) end
		b:SetScript("OnClick", function() T.SetTab(key) end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			if key == "plan" then
				GameTooltip:AddLine("Plan")
				GameTooltip:AddLine("The pick you're on and the ones after it.", 0.7, 0.7, 0.7, true)
			else
				GameTooltip:AddLine("Here")
				GameTooltip:AddLine("Quests in this zone whose reward is an upgrade. In a dungeon or raid: everything that drops for your spec, boss by boss, upgrades marked. Opens by itself when you go in.", 0.7, 0.7, 0.7, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.tabButtons[key] = b
		prevTab = b
	end
	local scroll = K.scrollArea(frame)
	scroll:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	frame.scroll = scroll
	local body = scroll.child
	body:SetWidth(save().w or WIDTH)
	frame.body = body
	-- The current pick, the tracker's one focus (as Polestar's person in
	-- focus): a 2px accent bar at the edge, the item's icon in the gutter,
	-- its name in Name type and its quality's colour, a muted line of slot
	-- and time, where it comes from; then what to do now as a goal line
	-- under the accent glyph, and its buttons on the text edge.
	frame.card = CreateFrame("Frame", nil, body)
	frame.card.bar = K.tex(frame.card, "ARTWORK", "accent")
	frame.card.bar:SetWidth(2)
	frame.card.bar:SetPoint("TOPLEFT"); frame.card.bar:SetPoint("BOTTOMLEFT")
	frame.icon = body:CreateTexture(nil, "ARTWORK")
	frame.icon:SetSize(22, 22)
	frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	frame.item = K.text(body, "name", "text")
	frame.name = K.text(body, "small", "textDim")
	frame.src = K.text(body, "small", "textMuted")
	frame.src:SetWordWrap(true)
	frame.nowGlyph = body:CreateTexture(nil, "ARTWORK")
	frame.nowGlyph:SetSize(15, 15)
	frame.now = K.text(body, "goal", "text")
	frame.now:SetWordWrap(true)
	frame.go = K.primary(body, "Guide me", function() if frame.current then T.GuideMe(frame.current) end end, 100)
	frame.go:SetHeight(28)
	frame.go.tooltip = function(tt)
		tt:AddLine("Guide me")
		tt:AddLine("Polestar's guide for this pick: the BiS Path route at this pick's step (its tab chosen, the window shown), or, with no route, Polestar's own guide for the item in a tab of its own.", 0.7, 0.7, 0.7, true)
	end
	-- Details: open the tracker on what this pick needs (right-click: BiS Path's panel).
	frame.open = K.pill(body, "Details", function()
		local cur = frame.current and frame.current.pick.id
		if save().open == cur then save().open = nil else save().open = cur end
		T.Refresh()
	end, 78)
	frame.open:SetHeight(28)
	frame.open:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	frame.open:HookScript("OnClick", function(_, button)
		if button == "RightButton" then
			local cur = frame.current and frame.current.pick.id
			if save().open == cur then save().open = nil else save().open = cur end -- undo the left-click toggle above
			BP.Toggle("plan"); if frame.current and BP.ShowDetails then BP.ShowDetails(frame.current) end
		end
	end)
	frame.open.tooltip = function(tt)
		tt:AddLine("Details")
		tt:AddLine("What this pick needs, here: the quest chain, this step's goals with your progress, things to bring, gold, reputation, time.", 0.7, 0.7, 0.7, true)
		tt:AddLine("Right-click: BiS Path's details panel", 0.6, 0.6, 0.6)
	end
	-- Link: the pick's item into the chat box (one opens if none is).
	frame.link = K.pill(body, "Link", function()
		if frame.current then BP.LinkInChat(frame.current.pick.id) end
	end)
	frame.link:SetHeight(28)
	frame.link:SetWidth(frame.link.label:GetStringWidth() + 32)
	frame.link.tooltip = function(tt)
		tt:AddLine("Link in chat")
		tt:AddLine("This pick's item in the chat box you are typing in, or a new one.", 0.7, 0.7, 0.7, true)
	end
	-- Fold the card to its name and slot line (and back); kept.
	frame.cardFold = CreateFrame("Button", nil, body)
	frame.cardFold:SetSize(16, 16)
	frame.cardFold.icon = frame.cardFold:CreateTexture(nil, "ARTWORK")
	frame.cardFold.icon:SetAllPoints()
	frame.cardFold.icon:SetVertexColor(BP.Color("textDim"))
	frame.cardFold:SetScript("OnClick", function() T.ToggleCard() end)
	frame.cardFold:SetScript("OnEnter", function(self)
		self.icon:SetVertexColor(BP.Color("text"))
		T.Tip(self)
		GameTooltip:AddLine(save().cardFolded and "Show this pick in full" or "Fold this pick to one line", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	frame.cardFold:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textDim")); GameTooltip:Hide() end)
	frame.dlines = {}
	frame.rows = {}
	-- The zone's own section: a rule across, then a heading in the accent.
	frame.zoneLine = K.tex(body, "ARTWORK", "textMuted", 0.35)
	frame.zoneLine:SetHeight(1)
	frame.zoneHead = K.text(body, "label", "accent")
	frame.zoneNone = K.text(body, "small", "textMuted")
	frame.zoneNone:SetJustifyH("LEFT")
	-- Full or hints only: what the zone list gives away (discovery is the point).
	-- Full or hints only (discovery is the point): filter segments at the
	-- tab strip's right, Small labels; the chosen one on the control ground.
	frame.hintSwitch = CreateFrame("Frame", nil, frame.tabs)
	frame.hintSwitch:SetSize(96, 20)
	frame.hintSwitch:SetPoint("RIGHT", frame.tabs, "RIGHT", -INSET + 4, 0)
	frame.hintSwitch.segs = {}
	local prevSeg
	for _, mode in ipairs({ "hints", "full" }) do
		local sb = CreateFrame("Button", nil, frame.hintSwitch)
		sb:SetHeight(20)
		sb.bg = K.tex(sb, "BACKGROUND", "panelAlt")
		sb.bg:SetAllPoints()
		sb.label = K.text(sb, "small", "textMuted", "CENTER")
		sb.label:SetPoint("CENTER")
		sb.label:SetText(mode == "full" and "Full" or "Hints")
		sb:SetWidth(sb.label:GetStringWidth() + 20)
		if prevSeg then sb:SetPoint("RIGHT", prevSeg, "LEFT", -2, 0) else sb:SetPoint("RIGHT", 0, 0) end
		sb:SetScript("OnClick", function()
			BP.Settings().discoverHints = mode
			T.Refresh()
		end)
		sb:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(mode == "full" and "Full" or "Hints")
			GameTooltip:AddLine(mode == "full" and "The item, the quest or boss, and Guide me to it."
				or "Only that an upgrade waits here, and for which slot: you find it.", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		sb:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.hintSwitch.segs[mode] = sb
		prevSeg = sb
	end
	function frame.hintSwitch:Sync(hints)
		for mode, sb in pairs(self.segs) do
			local on = (mode == "hints") == (hints and true or false)
			sb.bg:SetShown(on)
			sb.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
		end
	end
	frame.empty = K.text(body, "note", "textMuted", "CENTER")
	frame.empty:SetWordWrap(true)
	frame.empty:SetPoint("TOPLEFT", 10, -12)
	frame.empty:SetPoint("RIGHT", -10, 0)
	frame.empty:SetText("No plan yet. Open BiS Path (/bpath) and press Optimize.")
	-- First run: Optimize from here, with the window open on the plan.
	frame.start = K.primary(body, "Optimize", function()
		BP.Toggle("plan")
		if BP.RunOptimize then BP.RunOptimize() end
	end, 110)
	frame.start:SetHeight(24)
	frame.start.tooltip = function(tt)
		tt:AddLine("Optimize")
		tt:AddLine("Plans your upgrades with the window's settings: Effort Low for quick wins, Medium for the best value, High for everything.", 0.7, 0.7, 0.7, true)
	end
	frame.heads = {} -- list headers, by key (T.Header)
end

function T.ToggleCollapsed()
	local t = save()
	t.collapsed = not t.collapsed or nil
	T.Refresh()
end

function T.ToggleCard()
	save().cardFolded = not save().cardFolded or nil
	T.Refresh()
end

function T.Folded(key)
	local f = save().fold
	return f and f[key] or false
end

-- A list header, as Polestar's list folders: 28px, an optional glyph in the
-- gutter, the label (Label, textMuted, on the text edge), a count at the
-- right (Number), a chevron at the edge when it folds, a hairline under it.
-- Pooled by key; the whole header is the click when it folds.
local function header(key)
	local h = frame.heads[key]
	if h then return h end
	h = CreateFrame("Button", nil, frame.body)
	h:SetHeight(HEAD_H)
	h.hl = wash(h:CreateTexture(nil, "HIGHLIGHT"), "hover")
	h.hl:SetAllPoints()
	h.glyph = h:CreateTexture(nil, "ARTWORK")
	h.glyph:SetSize(14, 14)
	h.glyph:SetPoint("LEFT", GUTTER, 0)
	h.label = K.text(h, "label", "textMuted")
	h.label:SetPoint("RIGHT", -60, 0)
	h.count = K.text(h, "number", "textMuted", "RIGHT")
	h.chev = h:CreateTexture(nil, "ARTWORK")
	h.chev:SetSize(12, 12)
	h.chev:SetPoint("RIGHT", -INSET + 2, 0)
	h.chev:SetVertexColor(BP.Color("textDim"))
	h.rule = wash(h:CreateTexture(nil, "ARTWORK"), "divider")
	h.rule:SetHeight(1)
	h.rule:SetPoint("BOTTOMLEFT", INSET, 0); h.rule:SetPoint("BOTTOMRIGHT", -INSET, 0)
	h:SetScript("OnClick", function(self)
		if self.onFold then self.onFold(); T.Refresh() return end
		if not self.fold then return end
		local f = save().fold or {}
		save().fold = f
		f[self.fold] = not f[self.fold] or nil
		T.Refresh()
	end)
	h:SetScript("OnEnter", function(self)
		if not (self.fold or self.onFold) then return end
		T.Tip(self)
		if self.tip then GameTooltip:AddLine(self.tip, 1, 1, 1, true) end
		GameTooltip:AddLine(self.isFolded and "Click to open" or "Click to fold", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	h:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.heads[key] = h
	return h
end
T.Header = header

local function hideHeader(h) h:Hide(); h.label:Hide() end

-- Shows header `key` at y: o = { label, count, countColor, glyph, glyphColor,
-- labelColor, fold (a fold key), dim, or folded + onFold: its own fold, and
-- tip: a line over "Click to open" }. Returns the new y and whether folded.
local function showHeader(key, y, o)
	local h = header(key)
	local folded
	if o.onFold then folded = o.folded or false else folded = o.fold and T.Folded(o.fold) or false end
	h.fold, h.onFold, h.isFolded, h.tip = o.fold, o.onFold, folded, o.tip
	local folds = o.fold ~= nil or o.onFold ~= nil
	h:EnableMouse(folds)
	h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
	h.label:ClearAllPoints()
	if o.glyph then
		h.glyph:SetTexture(o.glyph)
		h.glyph:SetVertexColor(BP.Color(o.glyphColor or "textDim"))
		h.glyph:Show()
		h.label:SetPoint("LEFT", TEXT_X, 0)
	else
		h.glyph:Hide()
		h.label:SetPoint("LEFT", INSET, 0)
	end
	h.label:SetPoint("RIGHT", -70, 0)
	h.label:SetText(o.label)
	h.label:SetTextColor(BP.Color(o.labelColor or "textMuted"))
	h.label:Show()
	h.count:ClearAllPoints()
	h.count:SetPoint("RIGHT", folds and -INSET - 16 or -INSET, 0)
	h.count:SetText(o.count or "")
	h.count:SetTextColor(BP.Color(o.countColor or "textMuted"))
	h.chev:SetShown(folds)
	if folds then h.chev:SetTexture(K.MEDIA .. (folded and "chevron-right" or "chevron-down")) end
	h:SetAlpha(o.dim and 0.6 or 1)
	h:Show()
	return y + HEAD_H + 4, folded
end
T.ShowHeader = showHeader

local function hideHeaders()
	for _, h in pairs(frame.heads) do hideHeader(h) end
end

local function row(i)
	local r = frame.rows[i]
	if r then return r end
	-- A 24px row: the item's icon in the gutter, its name (Label) on the
	-- text edge, the value at the right, the chevron at the edge.
	r = CreateFrame("Button", nil, frame.body)
	r:SetHeight(ROW_H)
	r.hl = wash(r:CreateTexture(nil, "HIGHLIGHT"), "hover")
	r.hl:SetAllPoints()
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", GUTTER, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = K.text(r, "label", "textDim")
	r.name:SetPoint("LEFT", TEXT_X, 0)
	r.name:SetPoint("RIGHT", -84, 0)
	r.chev = r:CreateTexture(nil, "ARTWORK")
	r.chev:SetSize(12, 12)
	r.chev:SetPoint("RIGHT", -INSET + 2, 0)
	r.chev:SetVertexColor(BP.Color("textDim"))
	r.effort = K.text(r, "number", "textMuted", "RIGHT")
	r.effort:SetPoint("RIGHT", -INSET - 18, 0)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	-- Click: open or close its details here, as an accordion (one open at a
	-- time). Right-click: BiS Path's details panel.
	r:SetScript("OnClick", function(self, button)
		local e = self.entry
		if not e then return end
		if button == "RightButton" then
			if BP.ShowDetails then BP.Toggle("plan"); BP.ShowDetails(e) end
		else
			if save().open == e.pick.id then save().open = nil else save().open = e.pick.id end
			T.Refresh()
		end
	end)
	r:SetScript("OnEnter", function(self)
		T.Tip(self)
		GameTooltip:SetItemByID(self.entry.pick.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Click: what it needs, here  ·  Right-click: BiS Path's panel", 0.6, 0.6, 0.6)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.rows[i] = r
	return r
end

-- A row of the zone's upgrades: the item, the quest, the gain. Click: the
-- arrow to the quest giver.
local function zoneRow(i)
	frame.zrows = frame.zrows or {}
	local r = frame.zrows[i]
	if r then return r end
	-- A 24px row: the item's icon in the gutter, its name (Label) on the
	-- text edge, the value at the right, the chevron at the edge.
	r = CreateFrame("Button", nil, frame.body)
	r:SetHeight(ROW_H)
	r.hl = wash(r:CreateTexture(nil, "HIGHLIGHT"), "hover")
	r.hl:SetAllPoints()
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", GUTTER, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = K.text(r, "label", "textDim")
	r.name:SetPoint("LEFT", TEXT_X, 0)
	r.name:SetPoint("RIGHT", -84, 0)
	r.chev = r:CreateTexture(nil, "ARTWORK")
	r.chev:SetSize(12, 12)
	r.chev:SetPoint("RIGHT", -INSET + 2, 0)
	r.chev:SetVertexColor(BP.Color("textDim"))
	r.gain = K.text(r, "number", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -INSET - 18, 0)
	-- Your BiS (the plan's pick for a slot) or its runner-up: a tag left of
	-- the gain; BiS also an accent bar at the edge on a faint accent wash.
	r.mark = K.tex(r, "BACKGROUND", "accent")
	r.mark:SetAllPoints()
	r.mark:SetAlpha(0.08)
	r.bar = K.tex(r, "ARTWORK", "accent")
	r.bar:SetWidth(2)
	r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
	r.badge = CreateFrame("Frame", nil, r)
	r.badge:SetHeight(16)
	r.badge.bg = r.badge:CreateTexture(nil, "BACKGROUND")
	r.badge.bg:SetAllPoints()
	r.badge.label = K.text(r.badge, "small", "accent", "CENTER")
	r.badge.label:SetPoint("CENTER", 0, 0)
	-- Click: open it in place, as the picks above open (its arrow and link
	-- are buttons inside).
	r:SetScript("OnClick", function(self)
		local key = T.ZoneKey(self.up)
		if save().zopen == key then save().zopen = nil else save().zopen = key end
		T.Refresh()
	end)
	r:SetScript("OnEnter", function(self)
		local z = self.up
		if not z then return end
		T.Tip(self)
		if z.notUp then
			GameTooltip:SetItemByID(z.item)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  For your spec, but not an upgrade over what you wear"
				.. (z.atLevel and (" (you can wear it at " .. z.atLevel .. ")") or "") .. ".", 0.7, 0.7, 0.7, true)
			GameTooltip:AddLine("From " .. (z.boss or "a boss here") .. (z.chance and string.format(", %.0f%% chance", z.chance) or "") .. ".", 0.7, 0.7, 0.7, true)
			T.RankLine(z.rank, z.picked)
			GameTooltip:AddLine("Click: open it here", 0.6, 0.6, 0.6)
			GameTooltip:Show(); BP.Compare(GameTooltip)
			return
		end
		if z.boss or z.owner then
			if self.hints then GameTooltip:AddLine("An upgrade " .. (z.owner and "one of your characters holds" or "drops here"))
			else GameTooltip:SetItemByID(z.item); GameTooltip:AddLine(" ") end
			local gain = BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }) .. " " .. z.slot
			GameTooltip:AddLine("|cffe6ba66BiS Path|r  " .. gain .. (z.atLevel and (" at level " .. z.atLevel) or ""), 1, 1, 1, true)
			if z.owner then
				GameTooltip:AddLine("In " .. z.owner .. "'s " .. z.where .. ", not bound: mail it over.", 0.7, 0.7, 0.7, true)
			else
				GameTooltip:AddLine("From " .. (z.boss or "a boss here") .. (z.chance and string.format(", %.0f%% chance", z.chance) or "")
					.. (z.planned and ". A pick of your plan: Need it." or "."), 0.7, 0.7, 0.7, true)
			end
			if z.lasts then GameTooltip:AddLine("Stays good to level " .. z.lasts .. ".", BP.Color("accent")) end
			T.RankLine(z.rank, z.picked)
			local note = BP.GainNote({ gainPct = z.pct, newSlot = z.pct == nil })
			if note and not self.hints then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
			GameTooltip:AddLine("Click: open it here", 0.6, 0.6, 0.6)
			GameTooltip:Show(); BP.Compare(GameTooltip)
			return
		end
		if self.hints then
			GameTooltip:AddLine("An upgrade waits in this zone")
			GameTooltip:AddLine(BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }) .. " " .. z.slot
				.. ", from a quest you can take" .. (z.atLevel and (" at level " .. z.atLevel) or " now")
				.. (z.lasts and (". It stays good to level " .. z.lasts) or "") .. ".", 0.7, 0.7, 0.7, true)
			GameTooltip:AddLine("Hints only: switch to Full on the heading to see it.", 0.6, 0.6, 0.6, true)
			GameTooltip:AddLine("Click: open it here", 0.6, 0.6, 0.6)
			GameTooltip:Show()
			return
		end
		GameTooltip:SetItemByID(z.item)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("|cffe6ba66BiS Path|r  " .. (z.title or "A quest") .. (z.npcName and (" from " .. z.npcName) or ""), 1, 1, 1, true)
		GameTooltip:AddLine(BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }) .. " " .. z.slot
			.. (z.atLevel and (", a quest here at level " .. z.atLevel) or ", a quest you can take now here"), 0.42, 0.85, 0.6, true)
		if z.lasts then
			GameTooltip:AddLine("Stays good to level " .. z.lasts .. ": nothing you can get from quests, dungeons, crafts or vendors beats it by 10% before then. Worth getting while you're here.", BP.Color("accent"))
		end
		local note = BP.GainNote({ gainPct = z.pct, newSlot = z.pct == nil })
		if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
		if z.greyAt then
			GameTooltip:AddLine("Last chance: at level " .. z.greyAt .. " the quest goes grey, and Polestar and this list stop offering it.", BP.Color("warning"))
		end
		GameTooltip:AddLine("Click: open it here, with a Polestar guide for it", 0.6, 0.6, 0.6)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.zrows[i] = r
	return r
end

-- The pick's details, inside the tracker (Details): its lines from
-- BP.DetailLines, below the buttons. Returns the new y.
local function clearDetails()
	for _, fs in ipairs(frame.dlines) do fs:Hide() end
	if frame.accGuide then frame.accGuide:Hide(); frame.accLink:Hide() end
	if frame.zArrow then frame.zArrow:Hide(); frame.zLink:Hide() end
	frame.dn = 0
end

-- Lines of details at y (from BP.DetailLines' shape: { text, head, indent }),
-- from the shared pool. Returns the new y.
local function drawLines(lines, y, indent)
	local first = frame.dn + 1
	for _, l in ipairs(lines) do
		frame.dn = frame.dn + 1
		local n = frame.dn
		local fs = frame.dlines[n]
		if not fs then
			fs = frame.body:CreateFontString(nil, "OVERLAY")
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(true)
			frame.dlines[n] = fs
		end
		BP.Font(fs, l.head and "caption" or "small")
		fs:SetTextColor(BP.Color(l.head and "textMuted" or "textDim"))
		if l.head and n > first then y = y + 4 end
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", TEXT_X + (indent or 0) + (l.indent or 0), -y)
		fs:SetPoint("RIGHT", frame.body, "RIGHT", -INSET, 0)
		fs:SetText(l.text)
		fs:Show()
		y = y + fs:GetStringHeight() + (l.head and 4 or 2)
	end
	return y
end

-- withButtons: a pick from the list, opened as an accordion: Guide me under
-- its lines (Polestar to that pick, and the tracker with it).
local function detailsSection(e, y, indent, withButtons)
	if save().open ~= e.pick.id then return y end
	y = drawLines(BP.DetailLines and BP.DetailLines(e) or {}, y, indent)
	if withButtons then
		if not frame.accGuide then
			frame.accGuide = K.primary(frame.body, "Guide me", function()
				local it = frame.accEntry
				if not it then return end
				-- This pick becomes the tracker's (it follows Polestar on the
				-- BiS Path tab anyway; on another tab, this holds it).
				save().focus, save().open = it.pick.id, nil
				T.GuideMe(it)
				T.Refresh()
			end, 100)
			frame.accGuide:SetHeight(24)
			frame.accLink = K.pill(frame.body, "Link in chat", function()
				if frame.accEntry then BP.LinkInChat(frame.accEntry.pick.id) end
			end)
			frame.accLink:SetHeight(24)
			frame.accLink:SetWidth(frame.accLink.label:GetStringWidth() + 32)
		end
		frame.accEntry = e
		y = y + 4
		frame.accGuide:ClearAllPoints(); frame.accGuide:SetPoint("TOPLEFT", TEXT_X + (indent or 0), -y); frame.accGuide:Show()
		frame.accLink:ClearAllPoints(); frame.accLink:SetPoint("LEFT", frame.accGuide, "RIGHT", 6, 0); frame.accLink:Show()
		y = y + 26
	end
	return y + 8
end

-- Guide me: Polestar's guide for this pick. The BiS Path route when it is
-- open, its tab chosen and the step for this pick shown (the first one from
-- where the route stands); else Polestar's own guide for the item, in a tab
-- of its own; else the arrow to the next place.
function T.GuideMe(e)
	local P = Polestar
	local E = P and P.Engine
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e.pick.id)
	if E and E.GetTabs and E.SelectTab then
		local okT, tabs = pcall(E.GetTabs)
		for i, t in ipairs(okT and type(tabs) == "table" and tabs or {}) do
			if tostring(t.guideId or ""):find("bispath", 1, true) then
				pcall(E.SelectTab, i)
				local okG, g = pcall(E.GetGuide)
				local now = E.GetStepIndex and E.GetStepIndex() or 1
				local first, after
				for si, st in ipairs(okG and type(g) == "table" and g.steps or {}) do
					local mine = st.bpFor == e.pick.id or (name and type(st.note) == "string" and st.note:find("For: " .. name, 1, true))
					if mine then
						first = first or si
						if si >= (now or 1) and not after then after = si end
					end
				end
				local at = after or first
				if at and E.Goto and at ~= now then pcall(E.Goto, at) end
				if P.SetHidden then pcall(P.SetHidden, false) end
				BP.Print("Polestar: your BiS Path route" .. (at and (", at the step for " .. (name or "this pick")) or "") .. ".")
				return true
			end
		end
	end
	local L = P and P.Lookup
	if L and L.Guide then
		local okL, gid = pcall(L.Guide, "item", e.pick.id, e.src and e.src.row)
		if okL and gid then
			if P.SetHidden then pcall(P.SetHidden, false) end
			BP.Print("Polestar: its guide for " .. (name or "this pick") .. ", in a tab of its own. (Build Polestar route in BiS Path for all your picks in one.)")
			return true
		end
	end
	local map, x, y, title = K.nextPlace(e)
	local Nav = P and P.Nav and P.Nav.API
	if map and Nav and Nav.Navigate and Nav.Navigate("BiSPath", map, x, y, title or K.itemName(e.pick.id)) then
		BP.Print("Polestar has no guide for it: its arrow points to " .. tostring(title or "the next place") .. ".")
		return true
	end
	BP.Print("Polestar has no guide or place for this one.")
	return false
end

-- Hold the tracker by its top-left corner where it stands now, and keep that.
function T.PinTop()
	if not frame then return end
	local held = frame.bar or frame -- the bar is what you placed; the body opens off it
	local left, top = held:GetLeft(), held:GetTop()
	if not (left and top) then return end
	local t = save()
	t.point, t.rel, t.x, t.y = "TOPLEFT", "BOTTOMLEFT", left, top
	T.Place(frame.shownH or 0)
end

-- Opens down from the bar when its tallest body (T.MaxBody) fits below it;
-- near the bottom of the screen, with more room above, it opens up instead
-- (the bar stays put, the body sits over it). By where the bar is, not by
-- what is shown: Plan and Here differ in height, and swapping tabs must not
-- flip it. T.OpensUp says which way it went.
function T.Place(shown)
	if not frame then return end
	local t = save()
	if t.point ~= "TOPLEFT" or not (t.x and t.y) then return end
	local below = t.y - 28 - T.TabsHeight()
	local above = ((UIParent.GetHeight and UIParent:GetHeight()) or 0) - t.y
	local up = shown > 0 and below < T.MaxBody() and above > below
	T.OpensUp = up
	frame:ClearAllPoints()
	if up then frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", t.x, t.y - 28)
	else frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", t.x, t.y) end
	if frame.bar and frame.flipped ~= up then
		frame.flipped = up
		placeBand()
		local bar, scroll, tabs = frame.bar, frame.scroll, frame.tabs
		bar:ClearAllPoints(); scroll:ClearAllPoints(); tabs:ClearAllPoints()
		if up then
			bar:SetPoint("BOTTOMLEFT"); bar:SetPoint("BOTTOMRIGHT")
			tabs:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 0); tabs:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 0)
			scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
			scroll:SetPoint("BOTTOMRIGHT", tabs, "TOPRIGHT", 0, 0)
		else
			bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT")
			tabs:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0); tabs:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
			scroll:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, 0)
			scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
		end
	end
end

-- Back to where it starts (the menu's Reset window position).
function T.ResetPosition()
	local t = save()
	t.point, t.rel, t.x, t.y, t.w = nil, nil, nil, nil, nil
	if not frame then return end
	frame:ClearAllPoints()
	frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -220)
	frame:SetWidth(WIDTH)
	T.PinTop()
	T.Refresh()
end

-- Which zone, dungeon or alt row is open (one at a time, like the picks).
function T.ZoneKey(z)
	if not z then return nil end
	return ((z.owner and "a:") or (z.boss and "d:") or (z.chain and "c:") or "q:") .. tostring(z.item)
end

-- A Polestar guide for a zone or dungeon upgrade, in a tab of its own (the
-- active tab, often the leveling guide, stays): built from that very quest,
-- or that boss, among the item's sources. No guide: the arrow to the giver.
function T.ZoneGuide(z)
	local P = Polestar
	local L = P and P.Lookup
	local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(z.item)) or "it"
	if L and L.Guide then
		local source
		if L.Sources then
			local okS, rows = pcall(BP.ItemSources, z.item)
			for _, r in ipairs(okS and type(rows) == "table" and rows or {}) do
				local src = r.src or {}
				if (z.quest and r.type == "quest" and src.quest == z.quest) or (z.bossNpc and r.type == "drop" and src.npc == z.bossNpc) then source = r; break end
			end
		end
		local ok, gid, why = pcall(L.Guide, "item", z.item, source)
		if ok and gid then
			if P.SetHidden then pcall(P.SetHidden, false) end
			BP.Print("Polestar: a guide for " .. name .. " in a new tab" .. (z.title and (", from " .. z.title) or "") .. ".")
			return true
		end
		if ok and why == "tabs" then BP.Print("Polestar has six tabs open: close one for the guide to " .. name .. ".") return false end
	end
	local Nav = P and P.Nav and P.Nav.API
	if z.spot and Nav and Nav.Navigate and Nav.Navigate("BiSPath", z.spot.map, z.spot.x, z.spot.y, (z.npcName or "Quest giver") .. ": " .. (z.title or "")) then
		BP.Print("Polestar has no guide for " .. name .. ": its arrow points to " .. (z.npcName or "the quest giver") .. ".")
		return true
	end
	BP.Print("Polestar has no guide for " .. name .. ".")
	return false
end

-- An opened zone, dungeon or alt row: what it is and where, then its
-- buttons (a Polestar guide for it in a new tab; the item linked in chat). With hints
-- only, just that an upgrade waits. Returns the new y.
function T.ZoneDetails(z, y, hints)
	local lines = {}
	local function add(t) lines[#lines + 1] = { text = t } end
	local gain = BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }) .. " " .. z.slot
	if hints then
		add("An upgrade for your " .. z.slot:lower() .. " (" .. gain .. ") "
			.. ((z.owner and "is with one of your characters") or (z.boss and "drops in here") or "comes from a quest you can take here")
			.. (z.atLevel and (" at level " .. z.atLevel) or "") .. ". You find it.")
	elseif z.owner then
		add(gain .. (z.atLevel and (" at level " .. z.atLevel) or ""))
		add("In " .. z.owner .. "'s " .. z.where .. ", not bound: mail it over.")
	elseif z.notUp then
		add("Not an upgrade over what you wear" .. (z.atLevel and (" (wearable at " .. z.atLevel .. ")") or "") .. ".")
		add("From " .. (z.boss or "a boss here") .. (z.chance and string.format(", %.0f%% chance", z.chance) or ""))
	elseif z.boss then
		add(gain .. (z.atLevel and (" at level " .. z.atLevel) or ""))
		add("From " .. z.boss .. (z.chance and string.format(", %.0f%% chance", z.chance) or ""))
		if z.planned then add(K.colored("accent", "A pick of your plan: Need it.")) end
	elseif z.chain then
		add(gain)
		local c = z.chain
		add((z.title or "A quest chain") .. (c.total > 1 and string.format(": %d of %d done", c.done, c.total) or "")
			.. (z.seconds and (", " .. BP.EffortText(z.seconds) .. " to go") or ""))
		if c.next then add("Next here: " .. c.next .. (z.npcName and (" from " .. z.npcName) or "")) end
		for _, ch in ipairs(z.chips or {}) do
			if ch.tone == "warning" or ch.tone == "danger" then add(K.colored(ch.tone, ch.text)) end
		end
	else
		add(gain .. (z.atLevel and (", from level " .. z.atLevel) or ""))
		add((z.title or "A quest") .. (z.npcName and (" from " .. z.npcName) or ""))
	end
	if z.lasts and not hints then add(K.colored("accent", "Stays good to level " .. z.lasts .. ": worth getting while you're here.")) end
	if z.greyAt then add(K.colored("warning", "Last chance: grey at level " .. z.greyAt .. ", then Polestar stops offering it.")) end
	y = drawLines(lines, y, 0)
	if hints then return y + 6 end
	if not frame.zArrow then
		frame.zArrow = K.primary(frame.body, "Guide me", function()
			if frame.zEntry then T.ZoneGuide(frame.zEntry) end
		end, 100)
		frame.zArrow:SetHeight(24)
		frame.zArrow.tooltip = function(tt)
			tt:AddLine("Guide me")
			tt:AddLine("Polestar's guide to get this item, from this quest (or boss), in a new tab: the guide you are following stays.", 0.7, 0.7, 0.7, true)
		end
		frame.zLink = K.pill(frame.body, "Link in chat", function()
			local it = frame.zEntry
			if it then BP.LinkInChat(it.item) end
		end)
		frame.zLink:SetHeight(24)
		frame.zLink:SetWidth(frame.zLink.label:GetStringWidth() + 32)
	end
	frame.zEntry = z
	y = y + 4
	local x = TEXT_X
	if not z.owner then
		frame.zArrow:ClearAllPoints(); frame.zArrow:SetPoint("TOPLEFT", x, -y); frame.zArrow:Show()
		x = x + frame.zArrow:GetWidth() + 6
	end
	frame.zLink:ClearAllPoints(); frame.zLink:SetPoint("TOPLEFT", x, -y); frame.zLink:Show()
	return y + 24 + 10
end

-- One upgrade row: the item (or, with hints only, what kind of thing it is),
-- "lasts to 55" when it stays good, and the gain. Returns the new y.
local function zoneRowAt(i, z, y, hints)
	local r = zoneRow(i)
	r.up, r.hints = z, hints
	r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
	r.icon:SetTexture(hints and (K.MEDIA .. "info") or K.itemIcon(z.item))
	local kind = (z.owner and "Your other characters: ") or (z.boss and (z.boss .. ": ")) or "A quest here: "
	local name = hints and (kind .. z.slot) or K.itemName(z.item)
	if z.owner and not hints then name = name .. "  " .. K.colored("textMuted", z.owner .. (z.where == "bank" and "'s bank" or "")) end
	if z.atLevel then name = name .. "  " .. K.colored("textMuted", "at " .. z.atLevel) end
	if z.lasts then name = name .. "  " .. K.colored("accent", "lasts to " .. z.lasts) end
	if z.greyAt then name = name .. "  " .. K.colored("warning", "grey at " .. z.greyAt) end
	if z.chain and z.chain.total and z.chain.total > 1 then
		name = name .. "  " .. K.colored("textMuted", string.format("%d/%d", z.chain.done or 0, z.chain.total) .. (z.seconds and (" · " .. BP.EffortText(z.seconds)) or ""))
	end
	local isOpen = save().zopen == T.ZoneKey(z)
	r.name:SetText(name)
	r.chev:SetTexture(K.MEDIA .. (isOpen and "chevron-down" or "chevron-right"))
	if z.notUp then
		r.gain:SetText(z.atLevel and "" or "no gain")
		r.gain:SetTextColor(BP.Color("textMuted"))
		r.name:SetTextColor(BP.Color("textMuted"))
	else
		r.gain:SetText(BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }))
		r.gain:SetTextColor(BP.Color("success"))
		if hints then r.name:SetTextColor(BP.Color("textDim")) else r.name:SetTextColor(itemColor(z.item)) end
	end
	T.Mark(r, z.rank, z.picked)
	r:Show()
	y = y + ROW_H
	if isOpen then y = T.ZoneDetails(z, y + 2, hints) end
	return y
end

-- The tooltip's word on a row's mark: the slot's BiS or 2nd by your spec's
-- score, and whether it is your plan's pick.
function T.RankLine(rank, picked)
	local what = rank == 1 and "BiS: the best for its slot by your spec's score"
		or rank == 2 and "2nd: the second best for its slot by your spec's score" or nil
	if picked then
		GameTooltip:AddLine("Your plan's pick for its slot" .. (what and (" (" .. what:gsub("^%w+: ", "") .. ")") or "") .. ". Need it.", BP.Color("accent"))
		if rank ~= 1 then GameTooltip:AddLine("A better one is left out by your settings (effort, gold, crafting or content).", 0.6, 0.6, 0.6, true) end
	elseif what then
		GameTooltip:AddLine(what .. ". Not your plan's pick: your settings chose another.", 0.85, 0.85, 0.85, true)
	end
end

-- A row's mark: the tag says where it ranks (BiS, 2nd, or Pick for a pick
-- that is neither); the accent bar and wash say your plan goes for it.
function T.Mark(r, rank, picked)
	r.mark:SetShown(picked and true or false)
	r.bar:SetShown(picked and true or false)
	local text = (rank == 1 and "BiS") or (rank == 2 and "2nd") or (picked and "Pick") or nil
	if text then
		local hot = picked or rank == 1
		r.badge.label:SetText(text)
		r.badge.label:SetTextColor(BP.Color(hot and "accent" or "textDim"))
		local cr, cg, cb = BP.Color(hot and "accent" or "text")
		r.badge.bg:SetColorTexture(cr, cg, cb, hot and 0.18 or 0.08)
		r.badge:SetWidth(r.badge.label:GetStringWidth() + 12)
		r.badge:ClearAllPoints()
		local gw = (r.gain:GetText() or "") ~= "" and (r.gain:GetStringWidth() or 0) + 8 or 0
		r.badge:SetPoint("RIGHT", r, "RIGHT", -(INSET + 18 + gw), 0)
		r.badge:Show()
		r.name:SetPoint("RIGHT", -(84 + r.badge:GetWidth() + 4), 0)
	else
		r.badge:Hide()
		r.name:SetPoint("RIGHT", -84, 0)
	end
end

-- Tabs: Plan, and Here when the zone list is on (Settings, Upgrades where
-- you are). Here opens by itself in a dungeon or raid, and back to Plan when
-- you leave, unless you chose a tab yourself in between.
function T.HasHere() return BP.Settings().zoneUpgrades ~= false and BP.Zone ~= nil end
function T.Tab() return (save().tab == "here" and T.HasHere()) and "here" or "plan" end
function T.TabsHeight() return (frame and not save().collapsed and T.HasHere()) and TABS_H or 0 end
function T.SetTab(key)
	save().tab = (key == "here") and "here" or nil
	save().autoHere = nil
	if frame and frame.scroll then frame.scroll:SetVerticalScroll(0) end
	T.Refresh()
end
function T.EnteredInstance()
	if T.Tab() ~= "here" and T.HasHere() then save().tab = "here"; save().autoHere = true end
	T.Refresh()
end
function T.LeftInstance()
	if save().autoHere then save().tab = nil; save().autoHere = nil end
	T.Refresh()
end

local ALT_ROWS = 2 -- alt rows live at 1001.. in the row pool, apart from Here's
local function hidePlace()
	for _, r in ipairs(frame.zrows or {}) do r:Hide() end
	frame.zoneHead:Hide(); frame.zoneNone:Hide(); frame.zoneLine:Hide(); frame.hintSwitch:Hide()
	if frame.upSwitch then frame.upSwitch:Hide() end
end

-- In a dungeon: All (everything for your spec) or Upgrades (only upgrades and
-- your plan's picks), over its bosses. Settings keep it (hereUpOnly).
function T.UpOnly() return BP.Settings().hereUpOnly and true or false end
local function upSwitch()
	if frame.upSwitch then return frame.upSwitch end
	local sw = CreateFrame("Frame", nil, frame.body)
	sw:SetSize(140, 20)
	sw.segs = {}
	local prev
	for _, mode in ipairs({ "all", "up" }) do
		local sb = CreateFrame("Button", nil, sw)
		sb:SetHeight(20)
		sb.bg = K.tex(sb, "BACKGROUND", "panelAlt")
		sb.bg:SetAllPoints()
		sb.label = K.text(sb, "small", "textMuted", "CENTER")
		sb.label:SetPoint("CENTER")
		sb.label:SetText(mode == "all" and "All" or "Upgrades")
		sb:SetWidth(sb.label:GetStringWidth() + 20)
		if prev then sb:SetPoint("LEFT", prev, "RIGHT", 2, 0) else sb:SetPoint("LEFT", 0, 0) end
		sb:SetScript("OnClick", function()
			BP.Settings().hereUpOnly = (mode == "up") or nil
			T.Refresh()
		end)
		sb:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(mode == "all" and "All" or "Upgrades")
			GameTooltip:AddLine(mode == "all" and "Everything here for your spec, upgrades first, then the rest marked no gain."
				or "Only upgrades and your plan's picks: bosses with none are left out.", 0.7, 0.7, 0.7, true)
			GameTooltip:Show()
		end)
		sb:SetScript("OnLeave", function() GameTooltip:Hide() end)
		sw.segs[mode] = sb
		prev = sb
	end
	function sw:Sync()
		local up = T.UpOnly()
		for mode, sb in pairs(self.segs) do
			local on = (mode == "up") == up
			sb.bg:SetShown(on)
			sb.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
		end
	end
	frame.upSwitch = sw
	return sw
end

local function hidePlan()
	clearDetails()
	for _, r in ipairs(frame.rows) do r:Hide() end
	frame.icon:Hide(); frame.name:Hide(); frame.src:Hide(); frame.now:Hide(); frame.go:Hide(); frame.open:Hide(); frame.link:Hide()
	frame.card:Hide(); frame.item:Hide(); frame.nowGlyph:Hide(); frame.cardFold:Hide()
	if frame.more then frame.more:Hide() end
	for i = 1, ALT_ROWS do local r = frame.zrows and frame.zrows[1000 + i]; if r then r:Hide() end end
	frame.empty:Hide(); frame.start:Hide()
end

-- A boss's header in the Here tab: the kill glyph (a check once down), the
-- name in the NPC colour, its upgrades counted at the right.
local function bossHead(i, b, y, nothing)
	local ups = 0
	for _, it in ipairs(b.items) do if it.up then ups = ups + 1 end end
	local count = (b.killed and "down") or (nothing and "nothing for you")
		or (ups > 0 and (ups .. (ups == 1 and " upgrade" or " upgrades"))) or ""
	frame.bossHeads = frame.bossHeads or {}
	frame.bossHeads[i] = header("boss" .. i)
	return showHeader("boss" .. i, y, { label = b.name, labelColor = (b.killed and "textMuted") or (b.trash and "textDim") or "npc",
		glyph = K.MEDIA .. ((b.killed and "check") or (b.trash and "icon-collect") or "icon-kill"), glyphColor = b.killed and "success" or "textDim",
		count = count, countColor = (ups > 0 and not b.killed) and "success" or "textMuted", dim = b.killed })
end

-- A muted line in the Here tab when there is nothing to list.
local function noneLine(text, y)
	frame.zoneNone:SetText(text)
	frame.zoneNone:ClearAllPoints(); frame.zoneNone:SetPoint("TOPLEFT", 10, -y); frame.zoneNone:SetPoint("RIGHT", frame.body, "RIGHT", -10, 0)
	frame.zoneNone:Show()
	return y + frame.zoneNone:GetStringHeight() + 4
end

-- The Here tab. Out in the world, "In <zone>": every quest here whose reward
-- is an upgrade (lasting ones first), then what your next levels open. In a
-- dungeon or raid, "In <dungeon>": boss by boss, everything that drops for
-- your spec, upgrades first (your plan's picks first of all) with their
-- gain, then the rest, marked not an upgrade; a boss down gets a check.
-- With hints only, just the upgrades, as hints. Returns the new y.
local partFolds = {} -- a part header's fold, by its order, while you stay in one part
local function placeSection(y)
	hidePlace()
	local Z = BP.Zone
	local hints = Z.Hints and Z.Hints()
	local inst = BP.Moments and BP.Moments.Instance and BP.Moments.Instance()
	local n = 0
	y = y + 8
	-- The tab says where; its strip holds the Full / Hints switch.
	frame.hintSwitch:Sync(hints)
	frame.hintSwitch:Show()
	local min = BP.Settings().minUpgrade or 0
	local bar = min > 0 and ("an upgrade of " .. min .. "% or more") or "an upgrade"
	if inst then
		local ok, bosses = pcall(BP.Moments.DungeonLoot, inst)
		if not ok or type(bosses) ~= "table" then bosses = {} end
		-- All / Upgrades, over the bosses (hints show only upgrades anyway).
		local upOnly = T.UpOnly()
		if not hints then
			local sw = upSwitch()
			sw:Sync()
			sw:ClearAllPoints(); sw:SetPoint("TOPLEFT", INSET, -y)
			sw:Show()
			y = y + 20 + 8
		end
		local only = hints or upOnly
		local any, shownBoss = false, 0
		local function listOf(b)
			local list = {}
			for _, it in ipairs(b.items) do if it.up or it.picked or not only then list[#list + 1] = it end end
			return list
		end
		local function drawBoss(b)
			local list = listOf(b)
			if #list > 0 or (b.npc and not only) then
				any = any or #list > 0
				shownBoss = shownBoss + 1
				y = bossHead(shownBoss, b, y + (shownBoss > 1 and 8 or 0), #list == 0)
				for _, it in ipairs(list) do
					local z = it.up or { item = it.item, slot = it.slot, boss = it.mob or b.name, bossNpc = it.npc or b.npc, chance = it.chance,
						atLevel = it.atLevel, notUp = true, rank = it.rank, picked = it.picked }
					n = n + 1
					y = zoneRowAt(n, z, y, hints)
				end
			end
		end
		-- A place in parts (Blackrock Spire's Lower and Upper, Dire Maul's
		-- wings; Moments.PartHere). Known: the part you're in first, bare
		-- (the tab names it), then the trash, then each other part folded
		-- at the bottom with its upgrades counted (a click opens it), so a
		-- small tracker shows your part. Not known: every part under its
		-- header, open, then the trash.
		local J, M = BP.Journal, BP.Moments
		local wings = J and J.Wings and J.Wings(inst)
		local here = wings and M.PartHere and M.PartHere(inst)
		local inWing = {}
		local function partHead(gi, g)
			local order, ups, has = g.wing[1], 0, false
			for _, b in ipairs(bosses) do
				if inWing[b] == order then
					has = has or not only or #listOf(b) > 0
					if not b.killed then for _, it in ipairs(b.items) do if it.up then ups = ups + 1 end end end
				end
			end
			if not has then return end
			any = any or ups > 0
			local folded = partFolds[order]
			if folded == nil then folded = here ~= nil end
			y = showHeader("part" .. gi, y + 8, { label = g.wing[2],
				count = (ups > 0 and (ups .. (ups == 1 and " upgrade" or " upgrades"))) or "",
				countColor = ups > 0 and "success" or "textMuted", folded = folded,
				tip = g.wing[3] and (g.wing[2] .. ": " .. g.wing[3]) or nil,
				onFold = function() partFolds[order] = not folded end })
			if not folded then
				for _, b in ipairs(bosses) do if inWing[b] == order then drawBoss(b) end end
			end
		end
		if wings then
			local sig = inst.key .. "#" .. tostring(here and here[1])
			if partFolds.sig ~= sig then partFolds = { sig = sig } end
			for _, b in ipairs(bosses) do
				local w = (not b.trash) and b.npc and J.WingOf(inst, b)
				if w then inWing[b] = w[1] end
			end
		end
		if here then
			for _, b in ipairs(bosses) do if inWing[b] == here[1] then drawBoss(b) end end
		elseif wings then
			for gi, g in ipairs(wings) do if g.wing then partHead(gi, g) end end
		end
		for _, b in ipairs(bosses) do
			if not inWing[b] then drawBoss(b) end
		end
		if here then
			for gi, g in ipairs(wings) do if g.wing and g.wing[1] ~= here[1] then partHead(gi, g) end end
		end
		if #bosses == 0 then
			y = noneLine("Polestar has no loot list for " .. inst.name .. ".", y)
		elseif only and not any then
			y = noneLine("Nothing that drops here is " .. bar .. ".", y)
		end
		return y
	end
	local ok, ups = pcall(Z.Upgrades)
	if not ok or type(ups) ~= "table" then ups = {} end
	if #ups == 0 then
		y = noneLine((Z.Reading and Z.Reading()) and "Reading this zone's quests..." or ("No quest you can take here gives " .. bar .. "."), y)
	end
	for i = 1, #ups do
		n = n + 1
		y = zoneRowAt(n, ups[i], y, hints)
	end
	-- Quest chains for an upgrade whose next step is here.
	local skipQ = {}
	for _, u in ipairs(ups) do if u.quest then skipQ[u.quest] = true end end
	local okC, chains = pcall(Z.ChainsHere, nil, skipQ)
	if okC and type(chains) == "table" and #chains > 0 then
		y = showHeader("chains", y + 8, { label = "Quest chains: next step here", count = tostring(#chains) })
		for i = 1, #chains do
			n = n + 1
			y = zoneRowAt(n, chains[i], y, hints)
		end
	end
	-- What your next levels open here.
	local okS, soon = pcall(Z.Soon)
	if okS and type(soon) == "table" and #soon > 0 then
		y = showHeader("soon", y + 8, { label = "Soon: at your next levels", count = tostring(#soon) })
		for i = 1, #soon do
			n = n + 1
			y = zoneRowAt(n, soon[i], y, hints)
		end
	end
	return y
end

-- On the Plan tab, after the picks: upgrades your other characters hold for
-- you, a letter away. Returns the new y.
local ALT_MAX = ALT_ROWS
local function altSection(y)
	for i = 1, ALT_MAX do local r = frame.zrows and frame.zrows[1000 + i]; if r then r:Hide() end end
	local okA, alts = false, nil
	if BP.Alts then okA, alts = pcall(BP.Alts.Upgrades) end
	if okA and type(alts) == "table" and #alts > 0 then
		local folded
		y, folded = showHeader("alts", y + 8, { label = "On your other characters", count = tostring(#alts), fold = "alts" })
		local hints = BP.Zone and BP.Zone.Hints and BP.Zone.Hints()
		for i = 1, folded and 0 or math.min(ALT_MAX, #alts) do
			y = zoneRowAt(1000 + i, alts[i], y, hints)
		end
	end
	return y
end

-- The pick Polestar's current step is for, when the BiS Path tab is the one
-- Polestar is guiding (each step says "For: <item>"; new routes also carry
-- the item's ID). Returns the entry and the step index.
local function polestarPick(list)
	local E = Polestar and Polestar.Engine
	if not (E and E.GetGuide and E.GetStepIndex) then return nil end
	local okG, g = pcall(E.GetGuide)
	if not (okG and type(g) == "table" and tostring(g.id or ""):find("bispath", 1, true)) then return nil end
	local okI, i = pcall(E.GetStepIndex)
	local st = okI and i and g.steps and g.steps[i]
	if type(st) ~= "table" then return nil end
	for _, e in ipairs(list) do
		if st.bpFor and st.bpFor == e.pick.id then return e, i end
	end
	local note = type(st.note) == "string" and st.note or ""
	for _, e in ipairs(list) do
		local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(e.pick.id))
		if name and note:find("For: " .. name, 1, true) then return e, i end
	end
	return nil, i
end

-- Which pick is current: Polestar's step when you follow the BiS Path tab (a
-- pick you click in the list holds until Polestar moves to another step);
-- else the pick you clicked, until you have it; else the first in the plan's
-- order (value, with the trip from where you are).
function T.Current(list)
	list = list or picks()
	local ps, step = polestarPick(list)
	local st = save()
	if step and step ~= st.psStep then
		st.psStep = step
		if ps then st.focus = nil end -- Polestar moved on: follow it again
	end
	local Ev = BP.Events
	local faire = Ev and Ev.Faire and Ev.Faire()
	local focus = st.focus
	-- The Faire's last days: its pick goes first (unless you clicked another).
	if faire and faire.soon and not focus then
		for _, e in ipairs(list) do if Ev.IsFaire(e) and not have(e.pick.id) then return e end end
	end
	if ps and not have(ps.pick.id) and not focus then return ps end
	if focus then
		for _, e in ipairs(list) do if e.pick.id == focus and not have(e.pick.id) then return e end end
		save().focus = nil
	end
	-- A Faire that's closed: its picks wait (the list still shows them).
	local closed = faire and not faire.open
	-- A raid you're saved to this week waits too, until it resets.
	local function waits(e)
		local src = e.src
		local RL = BP.RaidLoot
		return src and src.kind == "raids" and src.bundle and RL and RL.Saved(src.bundle.name) ~= nil
	end
	for _, e in ipairs(list) do if not have(e.pick.id) and not (closed and Ev.IsFaire(e)) and not waits(e) then return e end end
	for _, e in ipairs(list) do if not have(e.pick.id) then return e end end
end

-- Polestar moves to the next step on its own (a quest done, a place reached):
-- look every two seconds and follow it.
local lastStep
local function followPolestar()
	if not (frame and frame:IsShown()) then return end
	local E = Polestar and Polestar.Engine
	local ok, i = pcall(function() return E and E.GetStepIndex and E.GetStepIndex() end)
	if ok and i ~= lastStep then
		lastStep = i
		T.Refresh()
	end
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, followPolestar) end

-- Shown on screen: you're working on the plan (hidden, your time isn't
-- counted; hidden only for a fight, it is).
local combatHidden = false
function T.Active() return frame ~= nil and (frame:IsShown() or combatHidden) end

-- The tallest the body grows before it scrolls: a third of the screen.
T.MIN_BODY = 60
-- A drag of the grip ended at w x h, from a height of `before`: the width,
-- and the tallest the body grows when the height moved.
function T.Sized(w, h, before)
	save().w = math.floor(w + 0.5)
	if before and math.abs(h - before) > 4 then
		save().maxBody = math.max(T.MIN_BODY, math.floor(h - 28 - T.TabsHeight() + 0.5))
	end
	T.PinTop() -- sizing can leave it held by another corner
	T.Refresh()
end
function T.AutoHeight() save().maxBody = nil; T.Refresh() end
function T.MaxBody()
	local m = save().maxBody
	if m then return math.max(T.MIN_BODY, m) end
	local h = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 0
	return math.max(320, math.floor((h or 0) * 0.45))
end

-- The window's height for a body this tall: up to MaxBody, then it scrolls.
local function fit(bodyH)
	frame.body:SetHeight(math.max(1, bodyH))
	local shown = math.min(bodyH, T.MaxBody())
	frame:SetHeight(28 + T.TabsHeight() + shown)
	placeBand()
	frame.shownH = shown
	T.Place(shown)
	local over = math.max(0, bodyH - shown)
	if frame.scroll:GetVerticalScroll() > over then frame.scroll:SetVerticalScroll(over) end
	frame.scroll:UpdateThumb()
end
T.Fit = fit

-- Guide me from a key binding: the tracker's current pick.
function T.GuideCurrent()
	local e = T.Current()
	if e then T.GuideMe(e) else BP.Print("No pick to guide to: Optimize first.") end
end

-- Fading, as Settings says: out of combat (show, or fade until you point at
-- it), in combat, and inside a raid (each show, fade, or hide). Faded, pointing at
-- the tracker brings it back; the change eases over FADE_TIME seconds.
T.FADE_TIME = 0.25
T.FADE_ALPHA = 0.3
local fader = CreateFrame("Frame")
local target, since = 1, 0

-- The faded look this moment calls for: "show", "fade" or "hide". Fighting,
-- the combat choice; inside a raid between fights, the raid one; else the
-- out-of-combat one.
function T.FadeMode()
	local s = BP.Settings()
	local fighting = (UnitAffectingCombat and BP.Known(UnitAffectingCombat("player"))) or T._inCombat
	if fighting then return s.trackerCombat or "show" end
	if IsInInstance then
		local _, kind = IsInInstance()
		if kind == "raid" then return s.trackerRaid or "show" end
	end
	return s.trackerIdle or "show"
end

local function hovered()
	return frame and frame:IsShown() and frame.IsMouseOver and frame:IsMouseOver() or false
end

local function step(_, dt)
	if not frame then fader:SetScript("OnUpdate", nil) return end
	local fading = T.FadeMode() == "fade"
	if fading then
		since = since + dt
		if since >= 0.15 then
			since = 0
			target = hovered() and 1 or (BP.Settings().trackerFadeAlpha or T.FADE_ALPHA)
		end
	end
	local a = frame:GetAlpha()
	if a ~= target then
		local d = (T.FADE_TIME > 0) and dt / T.FADE_TIME or 1
		a = (a < target) and math.min(target, a + d) or math.max(target, a - d)
		frame:SetAlpha(a)
	elseif not fading then
		fader:SetScript("OnUpdate", nil) -- settled, and nothing to watch
	end
end

function T.ApplyCombat()
	if not frame then return end
	local mode = T.FadeMode()
	if mode == "hide" then
		if frame:IsShown() then combatHidden = true; frame:Hide() end
	elseif combatHidden then
		combatHidden = false
		if not save().hidden then frame:Show(); T.Refresh() end
	end
	target = (mode == "fade" and not hovered()) and (BP.Settings().trackerFadeAlpha or T.FADE_ALPHA) or 1
	since = 0
	if T.FADE_TIME <= 0 then frame:SetAlpha(target) end
	if frame:GetAlpha() ~= target or mode == "fade" then fader:SetScript("OnUpdate", step)
	else fader:SetScript("OnUpdate", nil) end
end

function T.Refresh()
	if not frame or not frame:IsShown() then return end
	local list = picks()
	local plan = BP.LastPlan
	local total, got = 0, 0
	for _, e in ipairs(plan and plan.slots or {}) do
		if e.pick and e.src and not e.small and (not plan.limited or e.inSession or e.have) then
			total = total + 1
			if e.have or have(e.pick.id) then got = got + 1 end
		end
	end
	local current = T.Current(list)
	frame.current = current
	frame.progress:SetText(total > 0 and (got .. " / " .. total) or "")
	local collapsed = save().collapsed
	frame.fold.icon:SetTexture(K.MEDIA .. (collapsed and "chevron-down" or "chevron-up"))

	if current and collapsed then
		-- Folded, the bar is all there is: the pick and its slot.
		frame.title:SetText(K.itemName(current.pick.id) .. "  " .. K.colored("textMuted", current.slot.label))
		frame.title:SetTextColor(K.itemColor(current.pick.id))
	elseif current then
		frame.title:SetText("BiS Path")
		frame.title:SetTextColor(BP.Color("text"))
	else
		frame.title:SetText(total > 0 and "All picks in hand" or "BiS Path")
		frame.title:SetTextColor(BP.Color("text"))
	end
	if collapsed then
		frame.scroll:Hide()
		frame.tabs:Hide()
		frame:SetHeight(28)
		placeBand()
		frame.shownH = 0
		T.Place(0)
		return
	end
	frame.scroll:Show()

	hideHeaders()
	-- The tabs, when Here is on.
	local tab = T.Tab()
	if T.HasHere() then
		frame.tabs:Show()
		local inst = BP.Moments and BP.Moments.Instance and BP.Moments.Instance()
		frame.tabButtons.plan.label:SetText("Plan")
		local part = inst and BP.Moments.PartHere and BP.Moments.PartHere(inst)
		frame.tabButtons.here.label:SetText(inst and ("Here: " .. inst.name .. (part and ("  ·  " .. part[2]) or "")) or "Here")
		for key, b in pairs(frame.tabButtons) do
			local on = key == tab
			b.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
			b.line:SetShown(on); b.bg:SetShown(on)
			b:SetWidth(math.min(200, b.label:GetStringWidth() + 24))
		end
	else
		frame.tabs:Hide()
	end
	if tab == "here" then
		hidePlan()
		fit(placeSection(0) + 8)
		return
	end
	hidePlace()

	for _, r in ipairs(frame.rows) do r:Hide() end
	local y
	if not current then
		clearDetails()
		frame.icon:Hide(); frame.name:Hide(); frame.src:Hide(); frame.now:Hide(); frame.go:Hide(); frame.open:Hide(); frame.link:Hide()
		frame.card:Hide(); frame.item:Hide(); frame.nowGlyph:Hide(); frame.cardFold:Hide()
		if frame.more then frame.more:Hide() end
		frame.empty:SetText(total > 0 and "Every pick of the plan is in hand. Optimize again for the next ones."
			or "No plan yet. Choose an effort in BiS Path (Low: quick wins, Medium: best value, High: everything), then Optimize.")
		frame.empty:Show()
		local ey = 12 + frame.empty:GetStringHeight() + 10
		frame.start:ClearAllPoints(); frame.start:SetPoint("TOP", frame.body, "TOP", 0, -ey); frame.start:Show()
		ey = ey + 24 + 10
		fit(altSection(ey) + 8)
		return
	end
	frame.empty:Hide()
	frame.start:Hide()
	frame.icon:Show(); frame.name:Show(); frame.src:Show(); frame.now:Show(); frame.go:Show(); frame.open:Show(); frame.link:Show()
	frame.card:Show(); frame.item:Show(); frame.nowGlyph:Show()
	local spent = BP.PaceSpent and BP.PaceSpent(current.pick.id) or 0
	local grey = T.GreyAt(current)
	y = 14
	frame.icon:SetTexture(K.itemIcon(current.pick.id))
	frame.icon:ClearAllPoints(); frame.icon:SetPoint("TOPLEFT", 10, -y + 1)
	frame.item:SetText(K.itemName(current.pick.id))
	frame.item:SetTextColor(itemColor(current.pick.id))
	frame.item:ClearAllPoints(); frame.item:SetPoint("TOPLEFT", TEXT_X, -y); frame.item:SetPoint("RIGHT", frame.body, "RIGHT", -INSET - 20, 0)
	local cardFolded = save().cardFolded
	frame.cardFold.icon:SetTexture(K.MEDIA .. (cardFolded and "chevron-right" or "chevron-down"))
	frame.cardFold:ClearAllPoints(); frame.cardFold:SetPoint("TOPRIGHT", frame.body, "TOPRIGHT", -INSET + 2, -y + 1)
	frame.cardFold:Show()
	y = y + frame.item:GetStringHeight() + 3
	frame.name:SetText(current.slot.label .. "  ·  " .. BP.EffortText(BP.PickSeconds(current))
		.. (spent >= 60 and ("  ·  " .. BP.EffortText(spent):gsub("^~", "") .. " so far") or "")
		.. (grey and ("  ·  " .. K.colored("warning", "grey at " .. grey)) or ""))
	frame.name:ClearAllPoints(); frame.name:SetPoint("TOPLEFT", TEXT_X, -y); frame.name:SetPoint("RIGHT", frame.body, "RIGHT", -INSET, 0)
	y = y + frame.name:GetStringHeight() + 2
	-- Folded: the name and slot line only (Guide me's key binding still works).
	frame.src:SetShown(not cardFolded); frame.now:SetShown(not cardFolded); frame.nowGlyph:SetShown(not cardFolded)
	frame.go:SetShown(not cardFolded); frame.open:SetShown(not cardFolded); frame.link:SetShown(not cardFolded)
	if cardFolded then
		clearDetails()
		y = y + 8
		frame.card:ClearAllPoints(); frame.card:SetPoint("TOPLEFT", 0, -8); frame.card:SetSize(2, y - 12)
		y = y + 6
	else
		frame.src:SetText(K.sourceText(current.src))
		frame.src:ClearAllPoints(); frame.src:SetPoint("TOPLEFT", TEXT_X, -y); frame.src:SetPoint("RIGHT", frame.body, "RIGHT", -INSET, 0)
		y = y + frame.src:GetStringHeight() + 12
		-- What to do now: the goal line, under the accent glyph of its verb.
		frame.nowGlyph:SetTexture(verbGlyph(current.src and current.src.kind))
		frame.nowGlyph:SetVertexColor(BP.Color("accent"))
		frame.nowGlyph:ClearAllPoints(); frame.nowGlyph:SetPoint("TOPLEFT", GUTTER, -y)
		frame.now:SetText(BP.NowText(current) .. ((save().focus == current.pick.id) and ("  " .. K.colored("textMuted", "your pick")) or ""))
		frame.now:ClearAllPoints(); frame.now:SetPoint("TOPLEFT", TEXT_X, -y); frame.now:SetPoint("RIGHT", frame.body, "RIGHT", -INSET, 0)
		y = y + frame.now:GetStringHeight() + 12
		frame.go:ClearAllPoints(); frame.go:SetPoint("TOPLEFT", TEXT_X, -y)
		frame.open:ClearAllPoints(); frame.open:SetPoint("LEFT", frame.go, "RIGHT", 8, 0)
		frame.open.label:SetText(save().open == current.pick.id and "Less" or "Details")
		frame.open:SetWidth(frame.open.label:GetStringWidth() + 32)
		frame.link:ClearAllPoints(); frame.link:SetPoint("LEFT", frame.open, "RIGHT", 8, 0)
		-- The three fit the width: Guide me gives first, then Link goes (it's
		-- on the item's shift-click too).
		local room = (frame.body:GetWidth() or 0) - TEXT_X - INSET
		local rest = frame.open:GetWidth() + 8 + frame.link:GetWidth() + 8
		local goW = math.max(72, math.min(100, room - rest))
		frame.go:SetWidth(goW)
		frame.link:SetShown(room <= 0 or goW + rest <= room)
		y = y + 28 + 10
		clearDetails()
		y = detailsSection(current, y, 0, false)
		frame.card:ClearAllPoints(); frame.card:SetPoint("TOPLEFT", 0, -8); frame.card:SetSize(2, y - 12)
		y = y + 6
	end

	-- NEXT: the first LIST_MAX, or all of them (Show all): every pick can be
	-- looked over, and opened in place, without changing the current one.
	y = y + 4
	local waiting = 0
	for _, e in ipairs(list) do if e ~= current and not have(e.pick.id) then waiting = waiting + 1 end end
	local max = T.ListMax or LIST_MAX
	local limit = save().allNext and waiting or max
	local folded = false
	if waiting > 0 then
		y, folded = showHeader("next", y, { label = "Next picks", count = tostring(waiting), fold = "next" })
		frame.listHead = header("next").label
	end
	if folded then limit = 0 end
	local shown = 0
	for _, e in ipairs(list) do
		if e ~= current and not have(e.pick.id) and shown < limit then
			shown = shown + 1
			local r = row(shown)
			r.entry = e
			r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
			r.icon:SetTexture(K.itemIcon(e.pick.id))
			local isOpen = save().open == e.pick.id
			local greyAt = T.GreyAt(e)
			local fTag, fColor
			if BP.Events and BP.Events.IsFaire(e) then fTag, fColor = BP.Events.FaireTag() end
			r.name:SetText(K.itemName(e.pick.id) .. (greyAt and ("  " .. K.colored("warning", "grey at " .. greyAt)) or "")
				.. (fTag and ("  " .. K.colored(fColor, fTag)) or ""))
			r.name:SetTextColor(itemColor(e.pick.id))
			r.chev:SetTexture(K.MEDIA .. (isOpen and "chevron-down" or "chevron-right"))
			r.effort:SetText(BP.EffortText(BP.PickSeconds(e)))
			r:Show()
			y = y + ROW_H
			if isOpen then y = detailsSection(e, y + 2, 0, true) end
		end
	end
	if waiting > max and not folded then
		if not frame.more then
			frame.more = CreateFrame("Button", nil, frame.body)
			frame.more:SetHeight(ROW_H)
			frame.more.label = K.text(frame.more, "label", "accent")
			frame.more.label:SetPoint("LEFT", 0, 0)
			frame.more:SetScript("OnClick", function() save().allNext = not save().allNext or nil; T.Refresh() end)
			frame.more:SetScript("OnEnter", function(self) self.label:SetTextColor(BP.Color("text")) end)
			frame.more:SetScript("OnLeave", function(self) self.label:SetTextColor(BP.Color("accent")) end)
		end
		frame.more.label:SetText(save().allNext and "Show fewer" or ("Show all " .. waiting .. " picks"))
		frame.more:SetWidth(frame.more.label:GetStringWidth() + 4)
		frame.more:ClearAllPoints(); frame.more:SetPoint("TOPLEFT", TEXT_X, -y)
		frame.more:Show()
		y = y + ROW_H
	elseif frame.more then
		frame.more:Hide()
	end
	y = altSection(y + 4)
	fit(y + 8)
end

function T.Show()
	if not frame then build() end
	save().hidden = nil
	frame:Show()
	T.Refresh()
	if T.FadeMode() ~= "hide" then T.ApplyCombat() end -- shown by you: fade, but don't hide again
end
function T.Hide()
	save().hidden = true
	if frame then frame:Hide() end
end
function T.Toggle()
	if frame and frame:IsShown() then T.Hide() else T.Show() end
end

-- "Got it" in chat when a pick reaches your bags or you equip it.
local function noteGains()
	local plan = BP.LastPlan
	if not plan then return end
	local left = 0
	local gained = {}
	for _, e in ipairs(picks()) do
		local id = e.pick.id
		if have(id) then
			if owned[id] == false then gained[#gained + 1] = id end
			owned[id] = true
		else
			owned[id] = false
			left = left + 1
		end
	end
	for _, id in ipairs(gained) do
		local spent, est, partial = nil, nil, nil
		if BP.PaceDone then spent, est, partial = BP.PaceDone(id) end
		local took = ""
		if spent and est and spent >= 60 then
			took = "  ·  " .. (partial and "timed " or "took ") .. BP.EffortText(spent):gsub("^~", "")
				.. (partial and " (started part-way: not counted in your pace)" or (" (estimated " .. BP.EffortText(est):gsub("^~", "") .. ")"))
		end
		BP.Note("Got " .. BP.ItemLink(id) .. took .. "  ·  " .. left .. (left == 1 and " pick" or " picks") .. " left")
		if BP.Moments and BP.Moments.NoteGot then BP.Moments.NoteGot() end
	end
	-- A craft pick whose reagents are now all in your bags: time to craft it.
	for _, e in ipairs(picks()) do
		local bits, short = T.ReagentState(e)
		if bits then
			local now = short == 0
			if now and ready[e.pick.id] == false then
				BP.Note("Every reagent for " .. BP.ItemLink(e.pick.id) .. " is in your bags: craft it.", true)
			end
			ready[e.pick.id] = now
		end
	end
end

local pending = false
local function later()
	if pending then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		noteGains()
		T.Refresh()
	end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "ZONE_CHANGED_NEW_AREA", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_LOG_UPDATE", "UPDATE_FACTION", "PLAYER_LEVEL_UP" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", later)

-- Into and out of combat and raids: fade or hide as Settings says, back after.
local cev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do pcall(cev.RegisterEvent, cev, e) end
cev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then T._inCombat = true elseif event == "PLAYER_REGEN_ENABLED" then T._inCombat = false end
	T.ApplyCombat()
end)

-- After every Optimize (and a plan cleared), and at login with a saved plan.
BP.On("PLAN", function()
	K = K or BP.UIKit
	save().focus = nil
	noteGains() -- the baseline: what you already hold is not news
	if BP.LastPlan and not save().hidden then T.Show() else T.Refresh() end
end)
BP.On("LOGIN", function()
	K = BP.UIKit
	if BP.LastPlan and not save().hidden then
		C_Timer.After(1, function()
			for _, e in ipairs(picks()) do owned[e.pick.id] = have(e.pick.id) end
			T.Show()
		end)
	end
end)
