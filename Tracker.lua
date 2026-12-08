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
local ZONE_MAX = 3 -- upgrades listed from the zone you are in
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

local function save()
	local db = BP.Account()
	db.tracker = db.tracker or {}
	return db.tracker
end

local function build()
	K = BP.UIKit
	frame = CreateFrame("Frame", "BiSPathTracker", UIParent)
	frame:SetSize(save().w or WIDTH, 30)
	-- Wider or narrower from the corner grip; its height follows what it shows.
	frame.grip = BP.MakeResizable(frame, 230, 28, 560, 900, function(w)
		save().w = math.floor(w + 0.5)
		T.PinTop() -- sizing can leave it held by another corner
		T.Refresh()
	end)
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
	bg:SetAlpha(0.92)
	BP.Border(frame, 1, 1, 1, 0.12)

	-- The bar: star, the current pick, progress, collapse, close.
	local bar = CreateFrame("Button", nil, frame)
	bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(28)
	local barBg = K.tex(bar, "BACKGROUND", "sidebar")
	barBg:SetAllPoints()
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
	star:SetPoint("LEFT", 8, 0)
	star:SetTexture(K.MEDIA .. "star")
	star:SetVertexColor(BP.Color("accent"))
	frame.title = K.text(bar, "label", "text")
	frame.title:SetPoint("LEFT", star, "RIGHT", 6, 0)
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
		b.icon:SetVertexColor(BP.Color("textMuted"))
		b:SetScript("OnEnter", function(self)
			self.icon:SetVertexColor(BP.Color("text"))
			GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(tip); GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textMuted")); GameTooltip:Hide() end)
		b:SetScript("OnClick", onClick)
		return b
	end
	frame.fold = iconButton("chevron-up", -26, function() T.ToggleCollapsed() end, "Fold or open the tracker (or click its bar)")
	frame.openApp = iconButton("window", -48, function() BP.Toggle("plan") end, "Open BiS Path")
	iconButton("close", -4, function() T.Hide(); BP.Print("Tracker hidden: /bpath tracker shows it again.") end, "Hide the tracker")
	frame.bar = bar

	-- The body: the current pick, what to do now, actions, the picks still to get.
	-- The body fills the window under the bar: a frame with no height draws nothing.
	-- Inside a scroll area: past a third of the screen's height it scrolls
	-- (the mouse wheel) instead of growing down the screen.
	local scroll = K.scrollArea(frame)
	scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	frame.scroll = scroll
	local body = scroll.child
	body:SetWidth(save().w or WIDTH)
	frame.body = body
	frame.icon = body:CreateTexture(nil, "ARTWORK")
	frame.icon:SetSize(30, 30)
	frame.icon:SetPoint("TOPLEFT", 10, -10)
	frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	frame.name = K.text(body, "body", "text")
	frame.name:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 8, 0)
	frame.name:SetPoint("RIGHT", -10, 0)
	frame.src = K.text(body, "small", "textMuted")
	frame.src:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -3)
	frame.src:SetPoint("RIGHT", -10, 0)
	frame.now = K.text(body, "note", "text")
	frame.now:SetWordWrap(true)
	frame.now:SetPoint("TOPLEFT", frame.icon, "BOTTOMLEFT", 0, -8)
	frame.now:SetPoint("RIGHT", -10, 0)
	frame.go = K.primary(body, "Guide me", function() if frame.current then T.GuideMe(frame.current) end end, 100)
	frame.go:SetHeight(22)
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
	frame.open:SetHeight(22)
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
	frame.dlines = {}
	frame.rows = {}
	frame.listHead = K.text(body, "caption", "textMuted")
	frame.listHead:SetText("NEXT")
	-- The zone's own section: a rule across, then a heading in the accent.
	frame.zoneLine = K.tex(body, "ARTWORK", "textMuted", 0.35)
	frame.zoneLine:SetHeight(1)
	frame.zoneHead = K.text(body, "label", "accent")
	frame.zoneNone = K.text(body, "small", "textMuted")
	frame.zoneNone:SetJustifyH("LEFT")
	frame.soonHead = K.text(body, "caption", "textMuted")
	-- Full or hints only: what the zone list gives away (discovery is the point).
	frame.hintSwitch = CreateFrame("Button", nil, body)
	frame.hintSwitch:SetHeight(16)
	frame.hintSwitch.label = K.text(frame.hintSwitch, "small", "textMuted", "RIGHT")
	frame.hintSwitch.label:SetPoint("RIGHT", 0, 0)
	frame.hintSwitch:SetScript("OnClick", function()
		local st = BP.Settings()
		st.discoverHints = (st.discoverHints == "hints") and "full" or "hints"
		T.Refresh()
	end)
	frame.hintSwitch:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Full or hints")
		GameTooltip:AddLine("Full: the item, the quest and the arrow to its giver. Hints: only that an upgrade waits here, and for which slot; you find it.", 0.7, 0.7, 0.7, true)
		GameTooltip:AddLine("Click to switch", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	frame.hintSwitch:SetScript("OnLeave", function() GameTooltip:Hide() end)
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
	-- Section headings fold their section (kept between sessions).
	frame.heads = {}
	for _, key in ipairs({ "next", "zone", "alts" }) do
		local b = CreateFrame("Button", nil, body)
		b:SetHeight(16)
		b:SetScript("OnClick", function()
			local f = save().fold or {}
			save().fold = f
			f[key] = not f[key] or nil
			T.Refresh()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_LEFT")
			GameTooltip:AddLine(T.Folded(key) and "Click to open this section" or "Click to fold this section", 0.8, 0.8, 0.8)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		frame.heads[key] = b
	end
end

function T.ToggleCollapsed()
	local t = save()
	t.collapsed = not t.collapsed or nil
	T.Refresh()
end

function T.Folded(key)
	local f = save().fold
	return f and f[key] or false
end

-- A section heading: its text with a chevron, the click to fold it laid over.
local function heading(key, fs, label, y, x)
	local folded = T.Folded(key)
	fs:SetText(label .. "  " .. BP.InlineIcon(folded and "chevron-right" or "chevron-down", 9, "textMuted"))
	fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", x or 10, -y); fs:Show()
	local b = frame.heads[key]
	b:ClearAllPoints(); b:SetPoint("TOPLEFT", (x or 10) - 2, -y + 2)
	b:SetWidth(fs:GetStringWidth() + 8)
	b:Show()
	return folded
end

local function row(i)
	local r = frame.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, frame.body)
	r:SetHeight(18)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(14, 14)
	r.icon:SetPoint("LEFT", 10, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = K.text(r, "small", "textDim")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetPoint("RIGHT", -60, 0)
	r.effort = K.text(r, "small", "textMuted", "RIGHT")
	r.effort:SetPoint("RIGHT", -10, 0)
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
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetItemByID(self.entry.pick.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Click: what it needs, here  ·  Right-click: BiS Path's panel", 0.6, 0.6, 0.6)
		GameTooltip:Show()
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
	r = CreateFrame("Button", nil, frame.body)
	r:SetHeight(18)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(14, 14)
	r.icon:SetPoint("LEFT", 10, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = K.text(r, "small", "textDim")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetPoint("RIGHT", -60, 0)
	r.gain = K.text(r, "small", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -10, 0)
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
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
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
			GameTooltip:AddLine("Click: open it here", 0.6, 0.6, 0.6)
			GameTooltip:Show()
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
		if z.greyAt then
			GameTooltip:AddLine("Last chance: at level " .. z.greyAt .. " the quest goes grey, and Polestar and this list stop offering it.", BP.Color("warning"))
		end
		GameTooltip:AddLine("Click: open it here, with a Polestar guide for it", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.zrows[i] = r
	return r
end

-- The pick's details, inside the tracker (Details): its lines from
-- BP.DetailLines, below the buttons. Returns the new y.
local function clearDetails()
	for _, fs in ipairs(frame.dlines) do fs:Hide() end
	if frame.accGuide then frame.accGuide:Hide() end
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
		fs:SetPoint("TOPLEFT", 10 + (indent or 0) + (l.indent or 0), -y)
		fs:SetPoint("RIGHT", frame.body, "RIGHT", -10, 0)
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
			frame.accGuide:SetHeight(20)
		end
		frame.accEntry = e
		y = y + 4
		frame.accGuide:ClearAllPoints(); frame.accGuide:SetPoint("TOPLEFT", 10 + (indent or 0), -y); frame.accGuide:Show()
		y = y + 20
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

-- Opens down from the bar when the body fits below it; near the bottom of the
-- screen, with more room above, it opens up instead (the bar stays put, the
-- body sits over it). T.OpensUp says which way it went.
function T.Place(shown)
	if not frame then return end
	local t = save()
	if t.point ~= "TOPLEFT" or not (t.x and t.y) then return end
	local below = t.y - 28
	local above = ((UIParent.GetHeight and UIParent:GetHeight()) or 0) - t.y
	local up = shown > 0 and below < shown and above > below
	T.OpensUp = up
	frame:ClearAllPoints()
	if up then frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", t.x, t.y - 28)
	else frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", t.x, t.y) end
	if frame.bar and frame.flipped ~= up then
		frame.flipped = up
		local bar, scroll = frame.bar, frame.scroll
		bar:ClearAllPoints(); scroll:ClearAllPoints()
		if up then
			bar:SetPoint("BOTTOMLEFT"); bar:SetPoint("BOTTOMRIGHT")
			scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
			scroll:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 0)
		else
			bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT")
			scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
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
	return ((z.owner and "a:") or (z.boss and "d:") or "q:") .. tostring(z.item)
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
			local okS, rows = pcall(L.Sources, "item", z.item)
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
	elseif z.boss then
		add(gain .. (z.atLevel and (" at level " .. z.atLevel) or ""))
		add("From " .. z.boss .. (z.chance and string.format(", %.0f%% chance", z.chance) or ""))
		if z.planned then add(K.colored("accent", "A pick of your plan: Need it.")) end
	else
		add(gain .. (z.atLevel and (", from level " .. z.atLevel) or ""))
		add((z.title or "A quest") .. (z.npcName and (" from " .. z.npcName) or ""))
	end
	if z.lasts and not hints then add(K.colored("accent", "Stays good to level " .. z.lasts .. ": worth getting while you're here.")) end
	if z.greyAt then add(K.colored("warning", "Last chance: grey at level " .. z.greyAt .. ", then Polestar stops offering it.")) end
	y = drawLines(lines, y, 20)
	if hints then return y + 6 end
	if not frame.zArrow then
		frame.zArrow = K.primary(frame.body, "Guide me", function()
			if frame.zEntry then T.ZoneGuide(frame.zEntry) end
		end, 100)
		frame.zArrow:SetHeight(20)
		frame.zArrow.tooltip = function(tt)
			tt:AddLine("Guide me")
			tt:AddLine("Polestar's guide to get this item, from this quest (or boss), in a new tab: the guide you are following stays.", 0.7, 0.7, 0.7, true)
		end
		frame.zLink = K.pill(frame.body, "Link in chat", function()
			local it = frame.zEntry
			local link = it and GetItemInfo and select(2, GetItemInfo(it.item))
			if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
		end)
		frame.zLink:SetHeight(20)
	end
	frame.zEntry = z
	y = y + 4
	local x = 30
	if not z.owner then
		frame.zArrow:ClearAllPoints(); frame.zArrow:SetPoint("TOPLEFT", x, -y); frame.zArrow:Show()
		x = x + frame.zArrow:GetWidth() + 6
	end
	frame.zLink:ClearAllPoints(); frame.zLink:SetPoint("TOPLEFT", x, -y); frame.zLink:Show()
	return y + 20 + 8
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
	if z.planned then name = name .. "  " .. K.colored("accent", "your pick") end
	if z.owner and not hints then name = name .. "  " .. K.colored("textMuted", z.owner .. (z.where == "bank" and "'s bank" or "")) end
	if z.atLevel then name = name .. "  " .. K.colored("textMuted", "at " .. z.atLevel) end
	if z.lasts then name = name .. "  " .. K.colored("accent", "lasts to " .. z.lasts) end
	if z.greyAt then name = name .. "  " .. K.colored("warning", "grey at " .. z.greyAt) end
	local isOpen = save().zopen == T.ZoneKey(z)
	r.name:SetText(name .. " " .. BP.InlineIcon(isOpen and "chevron-down" or "chevron-right", 9, "textMuted"))
	r.gain:SetText(BP.GainText({ gainPct = z.pct, newSlot = z.pct == nil, value = z.points }))
	r:Show()
	y = y + 18
	if isOpen then y = T.ZoneDetails(z, y + 2, hints) end
	return y
end

-- "In <zone>": a rule, the heading with the hint switch, up to ZONE_MAX
-- upgrades from quests here (lasting ones first), then what opens at your
-- next levels. Inside a dungeon, "In <dungeon>": what drops here that is an
-- upgrade (your plan's picks first), boss by boss. Then, when they hold any,
-- your other characters' upgrades for you. Returns the new y.
local DUNGEON_MAX, ALT_MAX = 5, 2
local function zoneSection(y)
	for _, r in ipairs(frame.zrows or {}) do r:Hide() end
	frame.soonHead:Hide()
	if frame.altHead then frame.altHead:Hide() end
	frame.heads.zone:Hide(); frame.heads.alts:Hide()
	local n = 0
	local Z = BP.Zone
	local hints = Z and Z.Hints and Z.Hints()
	if BP.Settings().zoneUpgrades == false or not Z then
		frame.zoneHead:Hide(); frame.zoneNone:Hide(); frame.zoneLine:Hide(); frame.hintSwitch:Hide()
	else
		local inst = BP.Moments and BP.Moments.Instance and BP.Moments.Instance()
		local ok, ups
		if inst then ok, ups = pcall(BP.Moments.DungeonUpgrades, inst) else ok, ups = pcall(Z.Upgrades) end
		if not ok or type(ups) ~= "table" then ups = {} end
		y = y + 6
		frame.zoneLine:ClearAllPoints()
		frame.zoneLine:SetPoint("TOPLEFT", 10, -y); frame.zoneLine:SetPoint("RIGHT", frame.body, "RIGHT", -10, 0)
		frame.zoneLine:Show()
		y = y + 9
		local folded = heading("zone", frame.zoneHead, BP.InlineIcon("icon-explore", 13, "accent") .. "  In " .. (inst and inst.name or Z.MapName())
			.. ((#ups > 0) and ("  " .. K.colored("textMuted", "(" .. #ups .. ")")) or ""), y)
		frame.hintSwitch.label:SetText(hints and "Hints" or "Full")
		frame.hintSwitch:SetWidth(frame.hintSwitch.label:GetStringWidth() + 8)
		frame.hintSwitch:ClearAllPoints(); frame.hintSwitch:SetPoint("RIGHT", frame.body, "TOPRIGHT", -10, -y - 8)
		frame.hintSwitch:Show()
		y = y + 20
		if folded then
			frame.zoneNone:Hide()
		elseif #ups == 0 then
			local min = BP.Settings().minUpgrade or 0
			local bar = min > 0 and ("an upgrade of " .. min .. "% or more") or "an upgrade"
			local text
			if inst then
				text = "Nothing that drops here is " .. bar .. "."
			elseif Z.Reading and Z.Reading() then
				text = "Reading this zone's quests..."
			else
				text = "No quest you can take here gives " .. bar .. "."
			end
			frame.zoneNone:SetText(text)
			frame.zoneNone:ClearAllPoints(); frame.zoneNone:SetPoint("TOPLEFT", 10, -y); frame.zoneNone:SetPoint("RIGHT", frame.body, "RIGHT", -10, 0)
			frame.zoneNone:Show()
			y = y + frame.zoneNone:GetStringHeight() + 4
		else
			frame.zoneNone:Hide()
			for i = 1, math.min(inst and DUNGEON_MAX or ZONE_MAX, #ups) do
				n = n + 1
				y = zoneRowAt(n, ups[i], y, hints)
			end
		end
		-- What your next levels open here (out in the world).
		local okS, soon = false, nil
		if not inst and not folded then okS, soon = pcall(Z.Soon) end
		if okS and type(soon) == "table" and #soon > 0 then
			y = y + 4
			frame.soonHead:SetText("SOON")
			frame.soonHead:ClearAllPoints(); frame.soonHead:SetPoint("TOPLEFT", 10, -y); frame.soonHead:Show()
			y = y + 16
			for i = 1, math.min(2, #soon) do
				n = n + 1
				y = zoneRowAt(n, soon[i], y, hints)
			end
		end
	end
	-- Your other characters: upgrades they hold for you, a letter away.
	local okA, alts = false, nil
	if BP.Alts then okA, alts = pcall(BP.Alts.Upgrades) end
	if okA and type(alts) == "table" and #alts > 0 then
		if not frame.altHead then frame.altHead = K.text(frame.body, "caption", "textMuted") end
		y = y + 4
		local folded = heading("alts", frame.altHead, "ON YOUR OTHER CHARACTERS  (" .. #alts .. ")", y)
		y = y + 16
		for i = 1, folded and 0 or math.min(ALT_MAX, #alts) do
			n = n + 1
			y = zoneRowAt(n, alts[i], y, hints)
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
	if ps and not have(ps.pick.id) and not st.focus then return ps end
	local focus = st.focus
	if focus then
		for _, e in ipairs(list) do if e.pick.id == focus and not have(e.pick.id) then return e end end
		save().focus = nil
	end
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
function T.MaxBody()
	local h = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 0
	return math.max(320, math.floor((h or 0) * 0.45))
end

-- The window's height for a body this tall: up to MaxBody, then it scrolls.
local function fit(bodyH)
	frame.body:SetHeight(math.max(1, bodyH))
	local shown = math.min(bodyH, T.MaxBody())
	frame:SetHeight(28 + shown)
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
	local fighting = (UnitAffectingCombat and UnitAffectingCombat("player")) or T._inCombat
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

	if current then
		-- The slot in the bar only when collapsed: open, the line below says it.
		frame.title:SetText(K.itemName(current.pick.id) .. (collapsed and ("  " .. K.colored("textMuted", current.slot.label)) or ""))
		frame.title:SetTextColor(K.itemColor(current.pick.id))
	else
		frame.title:SetText(total > 0 and "All picks in hand" or "BiS Path")
		frame.title:SetTextColor(BP.Color("text"))
	end
	if collapsed then
		frame.scroll:Hide()
		frame:SetHeight(28)
		frame.shownH = 0
		T.Place(0)
		return
	end
	frame.scroll:Show()

	for _, r in ipairs(frame.rows) do r:Hide() end
	local y
	if not current then
		clearDetails()
		frame.icon:Hide(); frame.name:Hide(); frame.src:Hide(); frame.now:Hide(); frame.go:Hide(); frame.open:Hide(); frame.listHead:Hide()
		frame.heads.next:Hide()
		if frame.more then frame.more:Hide() end
		frame.empty:SetText(total > 0 and "Every pick of the plan is in hand. Optimize again for the next ones."
			or "No plan yet. Choose an effort in BiS Path (Low: quick wins, Medium: best value, High: everything), then Optimize.")
		frame.empty:Show()
		local ey = 12 + frame.empty:GetStringHeight() + 10
		frame.start:ClearAllPoints(); frame.start:SetPoint("TOP", frame.body, "TOP", 0, -ey); frame.start:Show()
		ey = ey + 24 + 10
		fit(zoneSection(ey) + 8)
		return
	end
	frame.empty:Hide()
	frame.start:Hide()
	frame.icon:Show(); frame.name:Show(); frame.src:Show(); frame.now:Show(); frame.go:Show(); frame.open:Show()
	frame.icon:SetTexture(K.itemIcon(current.pick.id))
	local spent = BP.PaceSpent and BP.PaceSpent(current.pick.id) or 0
	local grey = T.GreyAt(current)
	frame.name:SetText(current.slot.label .. "  ·  " .. BP.EffortText(BP.PickSeconds(current))
		.. (spent >= 60 and ("  ·  " .. BP.EffortText(spent):gsub("^~", "") .. " so far") or "")
		.. (grey and ("  ·  " .. K.colored("warning", "grey at " .. grey)) or ""))
	frame.name:SetTextColor(BP.Color("textMuted"))
	frame.src:SetText(K.sourceText(current.src))
	frame.now:SetText(K.colored("accent", (save().focus == current.pick.id) and "Now (your pick): " or "Now: ") .. BP.NowText(current))
	y = 10 + 30 + 8 + frame.now:GetStringHeight() + 8
	frame.go:ClearAllPoints(); frame.go:SetPoint("TOPLEFT", 10, -y)
	frame.open:ClearAllPoints(); frame.open:SetPoint("LEFT", frame.go, "RIGHT", 6, 0)
	frame.open.label:SetText(save().open == current.pick.id and "Less" or "Details")
	y = y + 22 + 10
	clearDetails()
	y = detailsSection(current, y, 0, false)

	-- NEXT: the first LIST_MAX, or all of them (Show all): every pick can be
	-- looked over, and opened in place, without changing the current one.
	local waiting = 0
	for _, e in ipairs(list) do if e ~= current and not have(e.pick.id) then waiting = waiting + 1 end end
	local max = T.ListMax or LIST_MAX
	local limit = save().allNext and waiting or max
	frame.heads.next:Hide()
	local folded = false
	if waiting > 0 then
		folded = heading("next", frame.listHead, "NEXT  (" .. waiting .. ")", y)
		y = y + 16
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
			local done = have(e.pick.id)
			r.icon:SetDesaturated(done)
			local isOpen = save().open == e.pick.id
			local greyAt = T.GreyAt(e)
			r.name:SetText((done and (BP.InlineIcon("check", 10, "success") .. " ") or "") .. K.itemName(e.pick.id)
				.. " " .. BP.InlineIcon(isOpen and "chevron-down" or "chevron-right", 9, "textMuted")
				.. (greyAt and ("  " .. K.colored("warning", "grey at " .. greyAt)) or ""))
			r.effort:SetText(BP.EffortText(BP.PickSeconds(e)))
			r:Show()
			y = y + 18
			if isOpen then y = detailsSection(e, y + 2, 20, true) end
		end
	end
	if waiting == 0 then frame.listHead:Hide() end
	if waiting > max and not folded then
		if not frame.more then
			frame.more = CreateFrame("Button", nil, frame.body)
			frame.more:SetHeight(18)
			frame.more.label = K.text(frame.more, "small", "accent")
			frame.more.label:SetPoint("LEFT", 0, 0)
			frame.more:SetScript("OnClick", function() save().allNext = not save().allNext or nil; T.Refresh() end)
		end
		frame.more.label:SetText(save().allNext and ("Show fewer " .. BP.InlineIcon("chevron-up", 9, "accent"))
			or ("Show all " .. waiting .. " picks " .. BP.InlineIcon("chevron-down", 9, "accent")))
		frame.more:SetWidth(frame.more.label:GetStringWidth() + 4)
		frame.more:ClearAllPoints(); frame.more:SetPoint("TOPLEFT", 34, -y)
		frame.more:Show()
		y = y + 18
	elseif frame.more then
		frame.more:Hide()
	end
	y = zoneSection(y + 4)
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
		BP.Note("Got " .. (K and K.itemName(id) or ("item " .. id)) .. took .. "  ·  " .. left .. (left == 1 and " pick" or " picks") .. " left")
		if BP.Moments and BP.Moments.NoteGot then BP.Moments.NoteGot() end
	end
	-- A craft pick whose reagents are now all in your bags: time to craft it.
	for _, e in ipairs(picks()) do
		local bits, short = T.ReagentState(e)
		if bits then
			local now = short == 0
			if now and ready[e.pick.id] == false then
				BP.Note("Every reagent for " .. (K and K.itemName(e.pick.id) or ("item " .. e.pick.id)) .. " is in your bags: craft it.", true)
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
