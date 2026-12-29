-- BiS Path's window, drawn in Polestar's look (its Theme: palette, type
-- ladder, 1px hairlines). Two tabs: Plan (the Optimize controls and the
-- picks) and Guide (the class's quick-read guide).

local _, ns = ...
local BP = ns.BP

local W, H = 680, 720
local PAD = 16
local ROW_H = 40

local frame, tabs, pages = nil, {}, {}
local controls = {}
local rows = {}
local plan
local showDetails -- the details flyout (set further down)
local buildSettings -- the Settings tab (set further down)

---------------------------------------------------------------------------
-- Small widgets
---------------------------------------------------------------------------

local function tex(parent, layer, colorName, alphaMul)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	local r, g, b, a = BP.Color(colorName)
	t:SetColorTexture(r, g, b, (a or 1) * (alphaMul or 1))
	return t
end

-- A thin progress bar: a track and a fill that keeps its share as the track
-- resizes. bar:Set(fraction, colorName) or bar:Set(nil) to hide.
local function progressBar(parent, height)
	local track = parent:CreateTexture(nil, "ARTWORK")
	local r, g, b = BP.Color("text")
	track:SetColorTexture(r, g, b, 0.10)
	track:SetHeight(height or 3)
	local fill = parent:CreateTexture(nil, "OVERLAY")
	fill:SetPoint("TOPLEFT", track, "TOPLEFT")
	fill:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT")
	local bar = { track = track, fill = fill, frac = 0 }
	local function apply()
		local w = track:GetWidth() or 0
		fill:SetWidth(math.max(0.01, w * bar.frac))
		fill:SetShown(bar.frac > 0 and track:IsShown())
	end
	function bar:Set(frac, colorName)
		if not frac then track:Hide(); fill:Hide(); return end
		bar.frac = math.max(0, math.min(1, frac))
		local cr, cg, cb = BP.Color(colorName or "success")
		fill:SetColorTexture(cr, cg, cb, 0.9)
		track:Show()
		apply()
	end
	if parent.HookScript then parent:HookScript("OnSizeChanged", apply) end
	bar.apply = apply
	return bar
end

-- A guide's note cut to its first sentences (about two lines); the whole
-- of it is in Polestar's guide.
function BP.ShortNote(note, max)
	max = max or 200
	note = tostring(note or "")
	if #note <= max then return note end
	local cut = note:sub(1, max):match("^(.*[%.!?])%s") or note:sub(1, max):match("^(.*)%s")
	return (cut or note:sub(1, max)) .. " ..."
end

local function text(parent, role, colorName, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	BP.Font(fs, role or "body")
	fs:SetTextColor(BP.Color(colorName or "text"))
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

-- A pill button: filled with the accent when `on`, a hairline otherwise.
local function pill(parent, label, onClick, width)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(24)
	b.bg = tex(b, "BACKGROUND", "panelAlt")
	b.bg:SetAllPoints()
	b.label = text(b, "label", "textDim", "CENTER")
	b.label:SetPoint("CENTER")
	b.label:SetText(label)
	b:SetWidth(width or (b.label:GetStringWidth() + 18))
	BP.Border(b, 1, 1, 1, 0.12)
	function b:SetOn(on)
		self.on = on
		if on then
			local r, g, bb = BP.Color("accent")
			self.bg:SetColorTexture(r, g, bb, 0.16)
			self.label:SetTextColor(r, g, bb)
			BP.Border(self, r, g, bb, 0.7)
		else
			local r, g, bb = BP.Color("panelAlt")
			self.bg:SetColorTexture(r, g, bb, 1)
			self.label:SetTextColor(BP.Color("textDim"))
			BP.Border(self, 1, 1, 1, 0.12)
		end
	end
	b:SetScript("OnEnter", function(self)
		if not self.on then self.label:SetTextColor(BP.Color("text")) end
		if self.tooltip then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			self.tooltip(GameTooltip)
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		if not self.on then self.label:SetTextColor(BP.Color("textDim")) end
		GameTooltip:Hide()
	end)
	b:SetScript("OnClick", onClick)
	b:SetOn(false)
	return b
end

-- The big accent button.
local function primary(parent, label, onClick, width)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 140, 32)
	b.bg = tex(b, "BACKGROUND", "accent")
	b.bg:SetAllPoints()
	b.label = text(b, "heading", "onAccent", "CENTER")
	b.label:SetPoint("CENTER")
	b.label:SetText(label)
	b.hl = b:CreateTexture(nil, "HIGHLIGHT")
	b.hl:SetAllPoints()
	b.hl:SetColorTexture(1, 1, 1, 0.12)
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self)
		if not self.tooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		self.tooltip(GameTooltip)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	function b:SetBusy(busy, busyLabel)
		self:SetEnabled(not busy)
		self.label:SetText(busy and (busyLabel or "Working…") or label)
		self.bg:SetAlpha(busy and 0.55 or 1)
	end
	return b
end

local function caption(parent, s)
	local fs = text(parent, "caption", "textMuted")
	fs:SetText(string.upper(s))
	return fs
end

---------------------------------------------------------------------------
-- Popup menu (a row's right-click)
---------------------------------------------------------------------------

local menu, catcher
local function hideMenu() if menu then menu:Hide(); catcher:Hide() end end

local function showMenu(anchor, items)
	if not menu then
		catcher = CreateFrame("Button", nil, UIParent)
		catcher:SetAllPoints(UIParent)
		catcher:SetFrameStrata("FULLSCREEN")
		catcher:SetScript("OnClick", hideMenu)
		menu = CreateFrame("Frame", nil, UIParent)
		menu:SetFrameStrata("FULLSCREEN_DIALOG")
		menu.bg = tex(menu, "BACKGROUND", "bg")
		menu.bg:SetAllPoints()
		BP.Border(menu, 1, 1, 1, 0.14)
		menu.buttons = {}
	end
	for _, b in ipairs(menu.buttons) do b:Hide() end
	local width, y = 200, -6
	for i, it in ipairs(items) do
		local b = menu.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, menu)
			b:SetHeight(22)
			b.label = text(b, "label", "text")
			b.label:SetPoint("LEFT", 10, 0)
			b.label:SetPoint("RIGHT", -10, 0)
			b.hl = b:CreateTexture(nil, "HIGHLIGHT")
			b.hl:SetAllPoints()
			b.hl:SetColorTexture(1, 1, 1, 0.08)
			menu.buttons[i] = b
		end
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", 0, y)
		b:SetPoint("TOPRIGHT", 0, y)
		b.label:SetText(it.text)
		b.label:SetTextColor(BP.Color(it.header and "textMuted" or (it.color or "text")))
		b:SetEnabled(not it.header)
		b:SetScript("OnClick", function() hideMenu(); if it.func then it.func() end end)
		b:Show()
		width = math.max(width, b.label:GetStringWidth() + 24)
		y = y - 22
	end
	menu:SetSize(width, -y + 6)
	menu:ClearAllPoints()
	local x, cy = GetCursorPosition()
	local s = UIParent:GetEffectiveScale()
	menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, cy / s)
	catcher:Show()
	menu:Show()
end

---------------------------------------------------------------------------
-- Item helpers
---------------------------------------------------------------------------

local MEDIA = "Interface\\AddOns\\BiSPath\\media\\ui\\" -- our own art (tools/gen_media.py), not Polestar's
local KIND_ICON = { quests = "icon-accept", dungeons = "icon-dungeon", raids = "icon-elite", farming = "icon-kill", crafting = "icon-craft", vendors = "icon-vendor", pvp = "flag", faire = "icon-buy", auction = "icon-buy" }
BP.ShowMenu = function(anchor, items) showMenu(anchor, items) end

local function inlineIcon(name, size, colorName)
	local r, g, b = BP.Color(colorName or "textDim")
	return string.format("|T%s%s:%d:%d:0:0:64:64:0:64:0:64:%d:%d:%d|t", MEDIA, name, size, size, r * 255, g * 255, b * 255)
end
BP.InlineIcon = inlineIcon

local KIND_LABEL = { quests = "Quest", dungeons = "Dungeon", raids = "Raid", farming = "Farm", crafting = "Craft", vendors = "Vendor", pvp = "PvP", faire = "Faire", auction = "Auction House", owned = "Yours" }
local KIND_COLOR = { quests = "quest", dungeons = "npc", raids = "danger", farming = "place", crafting = "item", vendors = "textDim", pvp = "danger", faire = "item", auction = "warning", owned = "success" }

local function itemName(id)
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
	if not name then
		local C = Polestar and Polestar.Codex
		name = C and C.Name and C.Name("item", id)
	end
	return name or ("Item " .. id)
end

local function itemColor(id)
	local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
	if not q then -- not loaded yet: Polestar's item data has the quality
		local IDB = Polestar and Polestar.ItemDB
		local rec = IDB and IDB.Get and IDB.Get(id)
		q = rec and rec.quality
	end
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then return c.r, c.g, c.b end
	return BP.Color("text")
end

local function itemIcon(id)
	return (C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or (GetItemIcon and GetItemIcon(id)) or 134400
end

local function colored(colorName, s) return "|c" .. BP.Hex(colorName) .. s .. "|r" end

local function mapName(map)
	local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	return info and info.name or nil
end

-- Where quest `id` happens next: its giver (state "log": its hand-in), or,
-- for a quest that starts from an item (the Head of Ossirian), the item and
-- who drops it. from: the player's point (the nearest of several givers), or
-- nil for any.
-- -> { name, map, x, y, handIn, startItem, inBags } | nil
local function stopFor(id, state, from)
	local L, C = Polestar and Polestar.Lookup, Polestar and Polestar.Codex
	if not (id and L and L.QuestEnd and C and C.Quest) then return nil end
	local q = C.Quest(id)
	if not q then return nil end
	local st = q.start or {}
	local startItem = state ~= "log" and st.item and st.item[1]
	if startItem and not ((st.npc and st.npc[1]) or (st.object and st.object[1])) then
		local K = Polestar.Compat
		local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(startItem))
			or (C.Name and C.Name("item", startItem)) or ("item " .. startItem)
		local okB, count = pcall(function() return K and K.GetItemCount and K.GetItemCount(startItem, true) end)
		local rec = C.Item and C.Item(startItem)
		local dropper, best = nil, -1
		for _, s in ipairs(rec and rec.sources or {}) do
			if s.type == "drop" and s.npc and (s.chance or 0) > best then dropper, best = s.npc, s.chance or 0 end
		end
		local stop = { startItem = name, inBags = okB and (count or 0) > 0 }
		if dropper then
			local okD, at = pcall(L.QuestEnd, { npc = { dropper } }, from, nil, true)
			if okD and at and at.name then
				stop.name, stop.map, stop.x, stop.y = at.name, at.spawn and at.spawn.map, at.spawn and at.spawn.x, at.spawn and at.spawn.y
			else
				local n = C.Npc and C.Npc(dropper)
				stop.name = n and n.name or nil
			end
		end
		return stop
	end
	local ok, at = pcall(L.QuestEnd, state == "log" and q["end"] or q.start, from, nil, true)
	if not (ok and at and at.name) then return nil end
	local s = at.spawn or {}
	return { name = at.name, map = s.map, x = s.x, y = s.y, handIn = state == "log", hostile = at.hostile }
end

-- A stop in words: "from Duthorian Rall, Stormwind City", "hand in to …",
-- "starts from Head of Ossirian, dropped by …", "use … (in your bags)".
local function stopText(stop, fallbackZone)
	if not stop then return nil end
	if stop.startItem then
		if stop.inBags then return "use " .. colored("item", stop.startItem) .. colored("success", " (you have it)") end
		local zone = mapName(stop.map)
		local named = stop.name and stop.startItem:find(stop.name, 1, true)
		return "starts from " .. colored("item", stop.startItem)
			.. ((stop.name and not named) and (", dropped by " .. colored("npc", stop.name)) or "")
			.. (zone and colored("textMuted", ", " .. zone) or "")
	end
	local zone = mapName(stop.map) or fallbackZone
	return (stop.handIn and "hand in to " or "from ") .. colored(stop.hostile and "danger" or "npc", stop.name)
		.. (stop.hostile and colored("danger", " (other faction)") or "") .. (zone and colored("textMuted", ", " .. zone) or "")
end
BP.StopText = stopText
BP.StopFor = stopFor

-- A quest pick's chain, step by step: nil for a quest on its own.
-- withPlaces: true (every quest still to do) or "next" (only the next one).
-- -> { total, done, toGo, finished, step (index of the next), steps = { { id,
-- title, state, why, skipped, reward, next, stop } } }
local function chainSteps(qid, withPlaces)
	local L = Polestar and Polestar.Lookup
	if not (qid and L and L.ChainProgress) then return nil end
	local ok, prog = pcall(L.ChainProgress, qid)
	if not (ok and prog and prog.quests and #prog.quests > 1) then return nil end
	local out = { total = prog.total or #prog.quests, done = 0, steps = {} }
	for i, q in ipairs(prog.quests) do
		local s = { id = q.id, title = q.title or ("Quest " .. q.id), state = q.state, why = q.why, skipped = q.skipped,
			reward = q.id == qid, next = (i == prog.step and q.state ~= "done") }
		if q.state == "done" or q.skipped then out.done = out.done + 1 end
		-- "After an earlier quest" is what a numbered list already says: only
		-- other reasons (a level, a standing) are worth a line.
		if s.state == "later" and s.why and tostring(s.why):find("earlier quest", 1, true) then s.why = nil end
		if (withPlaces == true or (withPlaces == "next" and s.next)) and q.state ~= "done" and not q.skipped then
			s.stop = stopFor(q.id, q.state)
		end
		out.steps[i] = s
	end
	out.toGo = out.total - out.done
	out.finished = prog.done or out.toGo <= 0
	out.step = prog.done and out.total or prog.step
	return out
end
BP.ChainSteps = chainSteps

-- The chain as a row of marks: done, next, to come.
local function chainPips(chain)
	local t = {}
	for _, s in ipairs(chain.steps) do
		if s.state == "done" or s.skipped then t[#t + 1] = inlineIcon("check", 10, "success")
		elseif s.next then t[#t + 1] = inlineIcon("icon-accept", 10, "accent")
		else t[#t + 1] = inlineIcon("circle", 7, "textMuted") end
	end
	return table.concat(t, "")
end
BP.ChainPips = chainPips

-- How far along a pick is, for its row's bar: a chain's quests done (green),
-- else reputation toward the standing it needs (amber). -> fraction, color | nil
function BP.PickProgress(e)
	local row = e and e.src and e.src.row
	if row and row.type == "quest" and row.src then
		local chain = chainSteps(row.src.quest)
		if chain and chain.total > 0 then return chain.done / chain.total, "success" end
	end
	local rn = e and e.src and e.src.rankNeed
	if rn and rn.rank then
		local target = BP.PVP_RANK_POINTS[rn.rank]
		if target and target > 0 then return math.max(0, math.min(1, BP.PvPPoints() / target)), "warning" end
	end
	local need = e and e.src and e.src.repNeeds and e.src.repNeeds[1]
	if need and need.faction and BP.RepFraction then
		local frac = BP.RepFraction(need.faction, need.standing)
		if frac then return frac, "warning" end
	end
	return nil
end

-- A quest source's next stop: the giver of the chain's next quest, or the
-- hand-in once that quest is in your log.
-- -> stopFor's table plus title (the step's quest, when not the reward's) | nil
local function questStop(row, from)
	local qid = row and row.type == "quest" and row.src and row.src.quest
	if not qid then return nil end
	local id, state, title = qid, nil, nil
	local L = Polestar and Polestar.Lookup
	local K = Polestar and Polestar.Compat
	-- Done (the reward quest handed in): nowhere left to go.
	if K and K.IsQuestCompleted then
		local okD, done = pcall(K.IsQuestCompleted, qid)
		if okD and done then return nil end
	end
	if L and L.ChainProgress then
		local ok, prog = pcall(L.ChainProgress, qid)
		if ok and prog and prog.done then return nil end
		local step = ok and prog and prog.quests and prog.quests[prog.step]
		if step and step.state ~= "done" then id, state, title = step.id, step.state, step.title end
	end
	if not state then
		if K and K.IsOnQuest then
			local ok, on = pcall(K.IsOnQuest, qid)
			if ok and on then state = "log" end
		end
	end
	local stop = stopFor(id, state, from)
	if stop and id ~= qid then
		local C = Polestar.Codex
		local q = C and C.Quest and C.Quest(id)
		stop.title = title or (q and q.title)
	end
	return stop
end
BP.QuestStop = questStop

-- Who makes it, for a profession you don't have: "a blacksmith", "an engineer".
local CRAFTER = { blacksmithing = "a blacksmith", engineering = "an engineer", tailoring = "a tailor",
	leatherworking = "a leatherworker", alchemy = "an alchemist", enchanting = "an enchanter", cooking = "a cook",
	jewelcrafting = "a jewelcrafter", inscription = "a scribe", mining = "a miner", first = "a first aider" }
function BP.CrafterOf(prof)
	local key = tostring(prof or ""):lower():match("^(%a+)")
	return CRAFTER[key] or ("someone with " .. tostring(prof))
end

local function sourceText(src)
	if not src then return "" end
	local row = src.row or {}
	local color = KIND_COLOR[src.kind] or "text"
	local parts = { (KIND_ICON[src.kind] and (inlineIcon(KIND_ICON[src.kind], 12, color) .. " ") or "") .. "|c" .. BP.Hex(color) .. (KIND_LABEL[src.kind] or src.kind) .. "|r" }
	if row.label then
		-- A chain: how far along you are ("step 4 of 7"), or its length when
		-- you haven't started it ("7 steps"). The reward comes from its last.
		local chain = row.type == "quest" and row.src and chainSteps(row.src.quest)
		local n = chain and chain.total or src.chainQuests
		local where
		if chain and chain.finished then where = colored("success", "all " .. chain.total .. " done")
		elseif chain and chain.done > 0 then where = colored("accent", "step " .. math.min(chain.step, chain.total) .. " of " .. chain.total)
		elseif n and n > 1 then where = colored("accent", n .. " steps") end
		parts[#parts + 1] = row.label .. (where and ("  " .. where) or "")
	end
	if row.chance and row.chance > 0 and row.type ~= "quest" then parts[#parts + 1] = string.format("%.0f%%", row.chance) end
	-- Behind a key or attunement you don't have yet: its name, in warning.
	local lock = BP.LockFor(src)
	if lock and not BP.Sets.HasKey(lock) then
		parts[#parts + 1] = inlineIcon("lock", 11, "warning") .. " " .. colored("warning", "needs " .. lock.name)
	end
	-- A raid you're saved to this week: when it opens again.
	local rname = src.kind == "raids" and src.bundle and src.bundle.name
	local left = rname and BP.RaidLoot and BP.RaidLoot.Saved(rname)
	if left then
		parts[#parts + 1] = colored("warning", "saved: resets in " .. (left >= 86400 and (math.floor(left / 86400 + 0.5) .. " d") or BP.EffortText(left):gsub("^~", "")))
	end
	-- A summoned boss: the chain to the summon, and a hard fight.
	local sn = src.summonNeed
	if sn then
		parts[#parts + 1] = inlineIcon("lock", 11, "warning") .. " " .. colored("warning", (sn.seconds or 0) > 0
			and ("summoned: Tier 0.5 chain" .. (sn.at and (" step " .. sn.at) or "") .. " first") or "summoned: a hard fight, full group")
	end
	if src.kind == "pvp" then
		local need, mine = src.rank or 0, BP.PvPRank()
		if need > 0 then
			parts[#parts + 1] = (mine >= need) and colored("success", "rank " .. need .. ": you have it")
				or colored("warning", "rank " .. need .. " (you: " .. (mine > 0 and mine or "none") .. ")")
					.. colored("textMuted", ", opens week " .. (BP.PVP_RANK_WEEK[need] or "?") .. " of the season")
		end
		if src.honor then parts[#parts + 1] = colored("warning", "honor and battleground marks") end
		if row.label then parts[#parts + 1] = row.label end
		return table.concat(parts, "  ·  ")
	end
	if src.kind == "crafting" then
		-- The zone of a craft is only where its trainer happens to be: say
		-- instead whether you can make it yourself.
		local prof = row.label and row.label:match("^(%a[%a ]-)%s*%d*$")
		if prof and not BP.HasProfession(prof) then
			parts[#parts + 1] = "|c" .. BP.Hex("textMuted") .. "not yours: " .. BP.CrafterOf(prof) .. " or the AH|r"
		end
		return table.concat(parts, "  ·  ")
	end
	local where = row.zone
	if not where and row.detail then where = row.detail:match("·%s*(.+)$") or nil end
	-- A quest says who to see next: its giver, the giver of the chain's next
	-- quest, or the hand-in once it's in your log.
	local stop = row.type == "quest" and questStop(row) or nil
	if stop then
		parts[#parts + 1] = stopText(stop, where)
	elseif row.type == "rep" then
		-- A reputation vendor: the standing, then who sells it and where.
		local need = row.standing and BP.STANDING and BP.STANDING[row.standing]
		if need then parts[#parts + 1] = need end
		local C = Polestar and Polestar.Codex
		local npc = row.src and row.src.npc and C and C.Npc and C.Npc(row.src.npc)
		if npc and npc.name then
			parts[#parts + 1] = "from " .. colored("npc", npc.name) .. (row.zone and colored("textMuted", ", " .. row.zone) or "")
		elseif need == nil and where and where ~= row.label then
			parts[#parts + 1] = where
		elseif row.zone then
			parts[#parts + 1] = row.zone
		end
	elseif where and where ~= row.label then
		parts[#parts + 1] = where
	end
	if src.rough or src.unverified then parts[#parts + 1] = colored("warning", "rough estimate") end
	return table.concat(parts, "  ·  ")
end

---------------------------------------------------------------------------
-- Plan rows
---------------------------------------------------------------------------

local Refresh -- forward
local layoutCard -- forward (the settings card's groups)

-- One effort's option for a slot, in brief: "Item  (82%, ~45m, +12%)".
local function tierText(entry, o)
	if not o then return colored("textMuted", "nothing fits") end
	local gain = o.have and "have" or (o.gainPct and string.format("+%d%%", math.floor(o.gainPct + 0.5))) or (o.newSlot and "new") or nil
	return string.format("%s  |c%s(%d%%, %s%s)|r", itemName(o.id), BP.Hex("textMuted"), math.floor((o.pct or 1) * 100 + 0.5),
		BP.EffortText(o.src and o.src.seconds), gain and (", " .. gain) or "")
end

-- Sets slot `entry` to effort `t` (nil: the window's) at once: its pick
-- becomes that effort's option (entry.tiers, from the last run), so swapping
-- back and forth is instant; then a re-run puts the order, shared runs and
-- totals right (BP.RunOptimize: queued if one is running).
-- Shows slot `entry` at effort `eff` from what the last run found.
local function applyTier(entry, eff)
	local s = BP.Settings()
	local o = entry.tiers and entry.tiers[eff]
	entry.effort, entry.custom = eff, (s.slotEffort[entry.slot.key] and true) or nil
	if plan then
		plan.slotEffort = plan.slotEffort or {}
		plan.slotEffort[entry.slot.key] = s.slotEffort[entry.slot.key]
	end
	if o then
		local pick = { id = o.id, score = o.score, src = o.src, anySrc = o.src, allowed = true }
		for _, alt in ipairs(entry.alts or {}) do
			if alt.id == o.id then pick.linePct, pick.unique, pick.group = alt.linePct, alt.unique, alt.group end
		end
		if entry.pick and entry.pick.id == o.id then pick.linePct, pick.unique, pick.group = entry.pick.linePct, entry.pick.unique, entry.pick.group end
		entry.pick, entry.src, entry.why = pick, o.src, "best"
		entry.pct, entry.gain, entry.gainPct, entry.newSlot = o.pct, o.gain, o.gainPct, o.newSlot
		entry.value, entry.have, entry.small = o.value, o.have, o.small
		entry.gains = { o.gain }
		entry.order, entry.marginal, entry.added, entry.bundle, entry.trip, entry.perHour = nil, nil, nil, nil, nil, nil
	end
end

local function chooseTier(entry, t)
	BP.SetSlotEffort(entry.slot.key, t)
	applyTier(entry, t or BP.Settings().effort)
	Refresh()
	BP.RunOptimize()
end

-- Every slot at effort `eff` (a compare card), at once, then the re-run.
local function chooseAll(eff)
	BP.ApplyEffort(eff)
	BP.ClearSlotEfforts()
	if plan then
		plan.effort = eff
		for _, en in ipairs(plan.slots) do if en.tiers then applyTier(en, eff) end end
	end
	Refresh()
	BP.RunOptimize()
end
BP._chooseAll = chooseAll
BP._chooseTier = function(entry, t) chooseTier(entry, t) end

-- Menu lines to set slot `entry`'s effort: each effort with what it would
-- pick there, the slot's own marked; then back to the window's effort.
local function tierItems(entry)
	local s = BP.Settings()
	local items = { { text = "Effort for " .. entry.slot.label, header = true } }
	local current = entry.effort or (plan and plan.effort) or s.effort
	for _, t in ipairs(BP.EFFORTS) do
		local o = entry.tiers and entry.tiers[t]
		items[#items + 1] = {
			text = (t == current and "> " or "   ") .. BP.EFFORT_LABEL[t] .. ":  " .. tierText(entry, o),
			color = t == current and "accent" or nil,
			func = function() chooseTier(entry, t) end,
		}
	end
	if s.slotEffort and s.slotEffort[entry.slot.key] then
		items[#items + 1] = { text = "Use the window's effort (" .. BP.EFFORT_LABEL[s.effort] .. ")",
			func = function() chooseTier(entry, nil) end }
	end
	return items
end
BP._tierItems = tierItems

-- A plan row's right-click menu: its items (BP.RowMenuItems), then shown.
local function rowMenu(entry, only)
	local s = BP.Settings()
	local key = entry.slot.key
	local items = { { text = (entry.keep and itemName(entry.keep)) or (entry.pick and itemName(entry.pick.id)) or entry.slot.label, header = true } }
	-- A slot you have the pick for (or one under your threshold) back in the
	-- plan: the best upgrade your content allows, at any effort.
	if entry.chase then
		items[#items + 1] = { text = "Stop looking for a " .. entry.slot.label .. " upgrade", func = function() BP.SetChase(key, false); BP.RunOptimize() end }
	elseif entry.have or entry.small or not entry.pick then
		items[#items + 1] = { text = "Look for a " .. entry.slot.label .. " upgrade (any effort)", color = "accent", func = function() BP.SetChase(key, true); BP.RunOptimize() end }
	end
	-- Every option for the slot, by source: the Gear tab's Swap to list.
	local function allOptions()
		if BP.BisView and BP.BisView.ShowSwap then
			items[#items + 1] = { text = "All options for " .. entry.slot.label .. "…", color = "accent", func = function() BP.BisView.ShowSwap(key) end }
		end
	end
	if not entry.pick then allOptions(); if only then return items end showMenu(nil, items) return end
	if s.pins[entry.slot.key] == entry.pick.id then
		items[#items + 1] = { text = "Unpin from " .. entry.slot.label, func = function() s.pins[entry.slot.key] = nil; BP.RunOptimize() end }
	else
		items[#items + 1] = { text = "Pin to " .. entry.slot.label, func = function() s.pins[entry.slot.key] = entry.pick.id; s.skips[entry.pick.id] = nil; BP.RunOptimize() end }
	end
	items[#items + 1] = { text = "Skip this item", color = "danger", func = function() s.skips[entry.pick.id] = true; s.pins[entry.slot.key] = nil; BP.RunOptimize() end }
	allOptions()
	-- Every better item, whatever it takes, best gain first: choosing one pins it.
	if entry.more and #entry.more > 0 then
		local base = entry.moreBase or entry.pick.score or 0
		items[#items + 1] = { text = "Better options", header = true }
		for _, alt in ipairs(entry.more) do
			local gain = base > 0 and math.floor((alt.score / base - 1) * 100 + 0.5) or 0
			local src = alt.src or alt.anySrc or {}
			local where = src.row and (src.row.zone or src.row.detail)
			local have = BP.Sets and BP.Sets.Have and BP.Sets.Have(alt.id)
			local takes = have and "you have it" or BP.LuckText(src) or BP.EffortText(src.seconds)
			items[#items + 1] = {
				text = string.format("%s  (+%d%%, %s%s)", itemName(alt.id), gain, takes, (where and not have) and ("  ·  " .. where) or ""),
				func = function() s.pins[entry.slot.key] = alt.id; s.skips[alt.id] = nil; BP.RunOptimize() end,
			}
		end
	end
	if entry.tiers then
		for _, it in ipairs(tierItems(entry)) do items[#items + 1] = it end
	end
	if only then return items end
	showMenu(nil, items)
end
function BP.RowMenuItems(entry) return rowMenu(entry, true) end

local function chip(parent)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(18)
	f.bg = tex(f, "BACKGROUND", "panelAlt")
	f.bg:SetAllPoints()
	f.label = text(f, "caption", "textDim", "CENTER")
	f.label:SetPoint("CENTER")
	function f:Set(s, colorName, fill)
		self.label:SetText(s)
		self:SetWidth(self.fixed or (self.label:GetStringWidth() + 14))
		local r, g, b = BP.Color(colorName or "textDim")
		self.label:SetTextColor(r, g, b)
		self.bg:SetColorTexture(r, g, b, fill or 0.14)
		self:Show()
	end
	return f
end

local function makeRow(parent, i)
	local r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	r.stripe = tex(r, "BACKGROUND", "panelAlt", 0.55)
	r.stripe:SetAllPoints()
	r.stripe:SetShown(i % 2 == 0)
	r.hl = r:CreateTexture(nil, "HIGHLIGHT")
	r.hl:SetAllPoints()
	r.hl:SetColorTexture(1, 1, 1, 0.05)
	r.slot = text(r, "small", "textMuted")
	r.slot:SetPoint("LEFT", 10, 0)
	r.slot:SetWidth(66)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(26, 26)
	r.icon:SetPoint("LEFT", 80, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = text(r, "body", "text")
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
	r.name:SetPoint("RIGHT", -310, 0)
	r.src = text(r, "small", "textDim")
	r.src:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
	r.src:SetPoint("RIGHT", -310, 0)
	-- How far along: a chain's quests done, or reputation toward the standing.
	r.bar = progressBar(r, 2)
	r.bar.track:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 116, 3)
	r.bar.track:SetWidth(160)
	-- Show the way: one click points Polestar's arrow at the pick's next stop
	-- (the quest giver, the vendor, the boss's door).
	r.go = CreateFrame("Button", nil, r)
	r.go:SetSize(24, 24)
	r.go:SetPoint("RIGHT", -280, 0)
	r.go.icon = r.go:CreateTexture(nil, "ARTWORK")
	r.go.icon:SetSize(16, 16)
	r.go.icon:SetPoint("CENTER")
	r.go.icon:SetTexture(MEDIA .. "icon-goto")
	-- Quiet until pointed at: a bright pin on every row drew the eye from the items.
	r.go.icon:SetVertexColor(BP.Color("textMuted"))
	local goHl = r.go:CreateTexture(nil, "HIGHLIGHT")
	goHl:SetPoint("TOPLEFT", -3, 3); goHl:SetPoint("BOTTOMRIGHT", 3, -3)
	goHl:SetColorTexture(1, 1, 1, 0.12)
	r.go:SetScript("OnClick", function(self)
		local e = self:GetParent().entry
		if e and BP.GoTo then BP.GoTo(e) end
	end)
	r.go:SetScript("OnEnter", function(self)
		self.icon:SetVertexColor(BP.Color("place"))
		local e = self:GetParent().entry
		local place = e and BP.NextPlaceText and BP.NextPlaceText(e)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Show the way")
		if place then GameTooltip:AddLine(place, 1, 1, 1, true) end
		GameTooltip:AddLine("Points Polestar's arrow there.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	r.go:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textMuted")); GameTooltip:Hide() end)
	r.gain = text(r, "number", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -10, 0)
	r.gain:SetWidth(52)
	r.effort = chip(r)
	r.effort.fixed = 112
	r.effort:SetPoint("RIGHT", r.gain, "LEFT", -8, 0)
	-- The effort chip sets this slot's effort: a menu of what each would pick.
	r.effortBtn = CreateFrame("Button", nil, r)
	r.effortBtn:SetAllPoints(r.effort)
	r.effortBtn:SetScript("OnClick", function(self)
		local e = self:GetParent().entry
		if e and e.tiers then showMenu(self, tierItems(e)) end
	end)
	r.effortBtn:SetScript("OnEnter", function(self)
		local e = self:GetParent().entry
		if not (e and e.tiers) then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(e.slot.label .. " at each effort")
		for _, t in ipairs(BP.EFFORTS) do
			GameTooltip:AddDoubleLine(BP.EFFORT_LABEL[t] .. ((t == e.effort) and "  (this plan)" or ""), tierText(e, e.tiers[t]),
				0.7, 0.7, 0.7, 1, 1, 1)
		end
		if e.custom then GameTooltip:AddLine("Set for this slot by hand.", BP.Color("accent")) end
		GameTooltip:AddLine("Click: set this slot's effort", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	r.effortBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r.pct = chip(r)
	r.pct.fixed = 62
	r.pct:SetPoint("RIGHT", r.effort, "LEFT", -6, 0)
	r.flag = text(r, "caption", "accent", "RIGHT")
	r.flag:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
	r:SetScript("OnEnter", function(self)
		local e = self.entry
		if not (e and e.pick) then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if e.keep then
			GameTooltip:SetItemByID(e.keep)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("|c" .. BP.Hex("accent") .. "BiS Path|r")
			if e.why == "pinned" then
				GameTooltip:AddLine("Pinned to this slot: the plan doesn't look past it. Right-click to unpin.", BP.Color("accent"), true)
			else
				GameTooltip:AddLine("You have this, and nothing your content and effort allow beats it.", 0.4, 1, 0.4, true)
			end
			GameTooltip:AddLine("The plan's best otherwise: " .. itemName(e.pick.id) .. ".", 0.7, 0.7, 0.7, true)
			GameTooltip:AddLine("Right-click: look for an upgrade at any effort, or pick another item", 0.6, 0.6, 0.6, true)
			GameTooltip:Show(); BP.Compare(GameTooltip)
			return
		end
		GameTooltip:SetItemByID(e.pick.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("|c" .. BP.Hex("accent") .. "BiS Path|r")
		GameTooltip:AddLine(sourceText(e.src), 1, 1, 1, true)
		local stop = e.src and questStop(e.src.row)
		-- A chain at a glance: a mark per quest, how many are left, the next.
		local row0 = e.src and e.src.row
		local chain = row0 and row0.type == "quest" and row0.src and chainSteps(row0.src.quest)
		if chain then
			GameTooltip:AddLine(chainPips(chain) .. "  " .. (chain.done > 0
				and string.format("%d of %d quests done, %d to go", chain.done, chain.total, chain.toGo)
				or string.format("%d quests: the item is the last one's reward", chain.total)), 0.8, 0.8, 0.8, true)
			local nxt = chain.steps[chain.step]
			if nxt and nxt.state ~= "done" then
				GameTooltip:AddLine("Next: " .. colored("quest", nxt.title) .. (nxt.reward and colored("success", " (the reward quest)") or ""), 0.7, 0.7, 0.7, true)
			end
		end
		if e.src then
			local secs = BP.PickSeconds(e)
			local est = BP.IsEstimate(e.src, secs) and " (estimated)" or ""
			GameTooltip:AddDoubleLine("Time", BP.EFFORT_LABEL[BP.EffortTier(secs)] .. "  " .. BP.EffortText(secs) .. est, 0.7, 0.7, 0.7, 1, 1, 1)
			for _, line in ipairs(BP.TimeParts(e)) do GameTooltip:AddLine("   " .. line, 0.6, 0.6, 0.6, true) end
			local luck = BP.LuckLines(e.src)
			if luck then
				GameTooltip:AddDoubleLine("Raid", BP.LuckText(e.src), 0.7, 0.7, 0.7, 1, 0.82, 0.4)
				for _, l in ipairs(luck) do GameTooltip:AddLine("   " .. l, 0.6, 0.6, 0.6, true) end
			end
		end
		if e.src and (e.src.gold or 0) > 0 then
			GameTooltip:AddDoubleLine("Gold", BP.Money(e.src.gold), 0.7, 0.7, 0.7, 1, 1, 1)
		end
		if e.src and e.src.goldNote then GameTooltip:AddLine(e.src.goldNote, 0.7, 0.7, 0.7) end
		if e.gain ~= nil and not e.have then
			GameTooltip:AddDoubleLine("Upgrade", BP.GainText(e), 0.7, 0.7, 0.7, 1, 1, 1)
			local note = BP.GainNote(e)
			if note then GameTooltip:AddLine(note, 0.6, 0.6, 0.6, true) end
		end
		if e.small and e.passedBy then GameTooltip:AddLine("Outdone by " .. itemName(e.passedBy) .. ", which you equipped: left out of the plan.", BP.Color("warning"))
		elseif e.small then GameTooltip:AddLine("Under your Upgrade at least setting: left out of the route.", BP.Color("warning")) end
		GameTooltip:AddDoubleLine("Share of slot's best", string.format("%d%%", math.floor((e.pct or 1) * 100 + 0.5)), 0.7, 0.7, 0.7, 1, 1, 1)
		if plan and plan.lines and #plan.lines > 1 then
			for li, line in ipairs(plan.lines) do
				local share = e.pick.linePct and e.pick.linePct[li]
				local gn = e.gains and e.gains[li]
				GameTooltip:AddDoubleLine("  " .. line.label, string.format("%s%s", share and (math.floor(share * 100 + 0.5) .. "% of best") or "",
					gn and (gn > 0 and string.format("  ·  +%.1f", gn) or "  ·  have") or ""), 0.7, 0.7, 0.7, 1, 1, 1)
			end
		end
		if e.tiers then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(e.custom and ("This slot: " .. BP.EFFORT_LABEL[e.effort] .. " effort (set by hand)") or "At each effort", 0.7, 0.7, 0.7)
			for _, t in ipairs(BP.EFFORTS) do
				GameTooltip:AddDoubleLine("  " .. BP.EFFORT_LABEL[t], tierText(e, e.tiers[t]), 0.7, 0.7, 0.7, 1, 1, 1)
			end
		end
		if e.perHour then
			GameTooltip:AddDoubleLine("Value", string.format("#%d  ·  +%.1f gain per hour", e.order or 0, e.perHour), 0.7, 0.7, 0.7, 1, 1, 1)
		end
		if plan and not plan.exact then
			GameTooltip:AddLine("Scored with Forever Leveling BiS's level " .. plan.target .. " weights (an estimate: FLBiS itself scores only for your level).", 0.6, 0.6, 0.6, true)
		end
		if e.why == "wish" then GameTooltip:AddLine("On your Forever Leveling BiS wish list", BP.Color("accent")) end
		if e.why == "pinned" then GameTooltip:AddLine("Pinned to this slot", BP.Color("accent")) end
		if BP.Events and BP.Events.IsFaire(e) then
			local line, color = BP.Events.FaireLine()
			if line then GameTooltip:AddLine(line, BP.Color(color)) end
		end
		if e.why == "bundled" then GameTooltip:AddLine("Picked because it shares runs with your other picks", BP.Color("npc")) end
		if e.why == "ilvl" then GameTooltip:AddLine("Picked for its higher item level (within 2% of the best score)", BP.Color("npc")) end
		if e.conflict then GameTooltip:AddLine("Changed: " .. e.conflict .. " (you can only climb with one side)", BP.Color("warning")) end
		if e.src and e.src.noGuide then
			GameTooltip:AddLine("Polestar can't build a full guide for this one: the route gives its quests' pick-up and hand-in only. Its Details show the rest.", BP.Color("warning"))
		end
		if e.src and e.src.repNeeds and #e.src.repNeeds > 0 then
			for _, need in ipairs(e.src.repNeeds) do
				local needText = BP.RepGates and BP.RepGates.NeedText(need)
					or string.format("%s with %s", BP.STANDING and BP.STANDING[need.standing] or "?", need.name)
				GameTooltip:AddLine("Needs " .. needText .. " first: counted in its time", BP.Color("warning"))
				if BP.RepGates and need.faction then
					GameTooltip:AddLine("   ~" .. BP.EffortText(need.seconds):gsub("^~", "") .. " at " .. BP.RepGates.RateText(need.faction, need.have) .. " (estimated)", 0.6, 0.6, 0.6, true)
				end
			end
		end
		local sn = e.src and e.src.skillNeed
		if sn then
			local prof = (e.src.row and e.src.row.profession) or "the profession"
			GameTooltip:AddLine("Needs " .. prof .. " " .. sn.need .. " first (you: " .. (sn.rank > 0 and sn.rank or "none") .. "): counted in its time", BP.Color("warning"))
			GameTooltip:AddLine("   ~" .. BP.EffortText(sn.seconds):gsub("^~", "") .. " at about " .. math.floor(3600 / BP.SKILL_SECONDS + 0.5)
				.. " skill points an hour, materials included (estimated)", 0.6, 0.6, 0.6, true)
		end
		local rn = e.src and e.src.rankNeed
		if rn then
			GameTooltip:AddLine("Needs PvP rank " .. rn.rank .. " first (" .. BP.Commas(rn.points) .. " rank points to go): counted in its time", BP.Color("warning"))
			GameTooltip:AddLine("   ~" .. BP.EffortText(rn.seconds):gsub("^~", "") .. " at about " .. BP.RANK_POINTS_PER_HOUR
				.. " rank points an hour of battlegrounds (estimated); rank " .. rn.rank .. " opens in week " .. (rn.week or "?") .. " of the season", 0.6, 0.6, 0.6, true)
		end
		BP.AddEstimateNotes(GameTooltip, e.src)
		if e.bundle then
			local b = e.bundle
			GameTooltip:AddLine(string.format("Bundled with %d more from %s: %s together (%s one by one)",
				#b.members - 1, b.name or "the same place", BP.EffortText(b.seconds), BP.EffortText(b.alone)), BP.Color("npc"))
		end
		if not e.pick.src and e.why ~= "bundled" then GameTooltip:AddLine("No source fits your content and effort: shown for reference.", BP.Color("warning")) end
		if e.chase then GameTooltip:AddLine("Looking for an upgrade in this slot, at any effort: what you have is left out.", BP.Color("accent"), true) end
		if e.setLoss and not e.have then
			local l = e.setLoss
			GameTooltip:AddLine("Leaves " .. l.name .. ": " .. l.from .. " pieces worn, " .. l.to .. " after"
				.. (l.lost and (", losing (" .. l.from .. ") " .. l.lost) or "") .. ". The gain above already counts it.", BP.Color("warning"), true)
		end
		if e.inBags then GameTooltip:AddLine("You own it (bags, bank or your spec's gear set): equip it, nothing to get.", BP.Color("success"), true) end
		if e.src then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("Click for the details: " .. (stop and "the quest chain, what it asks and Polestar's guide" or "where to go and Polestar's guide"), BP.Color("accent"), true)
			if self.go:IsShown() then
				GameTooltip:AddLine(BP.InlineIcon("icon-goto", 12, "place") .. " Show the way: Polestar's arrow to " .. (stop and stop.name or "it"), BP.Color("accent"))
			end
		end
		GameTooltip:AddLine(e.have and not e.chase and "Right-click: look for an upgrade, pin, skip or set this slot's effort"
			or "Right-click: pin, skip, pick another or set this slot's effort", 0.6, 0.6, 0.6, true)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self, button)
		local e = self.entry
		if button == "RightButton" and e and not e.empty then rowMenu(e) return end
		if not (e and e.pick) then return end
		if button == "RightButton" then rowMenu(e)
		elseif IsModifiedClick("CHATLINK") then
			BP.LinkInChat(e.pick.id)
		elseif IsAltKeyDown() and BP.GoTo then
			BP.GoTo(e)
		elseif showDetails then
			showDetails(e)
		end
	end)
	return r
end

local function fillRow(r, e)
	r.entry = e
	r:SetAlpha(1)
	-- A slot whose effort was set by hand says so under its name.
	r.slot:SetText(e.chase and (e.slot.label .. "\n" .. colored("accent", "Upgrade"))
		or e.custom and (e.slot.label .. "\n" .. colored("accent", BP.EFFORT_LABEL[e.effort] or "")) or e.slot.label)
	r.effort:Hide(); r.pct:Hide(); r.flag:SetText(""); r.gain:SetText("")
	r.go:SetShown(e.pick ~= nil and e.src ~= nil and not e.have and BP.NextPlaceText ~= nil and BP.NextPlaceText(e) ~= nil)
	r.bar:Set(nil)
	if e.pick and e.src and not e.have and BP.PickProgress then
		-- Only once there's progress to show: an empty track reads as a divider.
		local frac, color = BP.PickProgress(e)
		if frac and frac > 0 then r.bar:Set(frac, color) end
	end
	if not e.pick then
		r.icon:SetTexture(136813) -- empty slot art
		r.icon:SetDesaturated(true)
		r.name:SetText(e.empty and "Not used with your weapon setup"
			or e.chase and "No upgrade in your content (raids, PvP...): right-click to stop looking" or "Nothing fits these choices")
		r.name:SetTextColor(BP.Color("textMuted"))
		r.src:SetText("")
		return
	end
	local id = e.keep or e.pick.id
	local yours = e.keep or (e.have and not e.inBags and not e.chase) -- nothing to get: the row is what you have
	r.icon:SetTexture(itemIcon(id))
	r.icon:SetDesaturated(not yours and e.pick.src == nil and e.why ~= "bundled")
	r.name:SetText(itemName(id))
	r.name:SetTextColor(itemColor(id))
	local extra = ""
	if e.src and e.src.group then extra = extra .. "  ·  |c" .. BP.Hex("warning") .. "Group|r" end
	if e.src and (e.src.gold or 0) > 0 then extra = extra .. "  ·  " .. (BP.Money(e.src.gold)) end
	if e.src and e.src.repNeeds and #e.src.repNeeds > 0 then extra = extra .. "  ·  |c" .. BP.Hex("warning") .. "reputation first|r" end
	if e.src and e.src.noGuide then extra = extra .. "  ·  |c" .. BP.Hex("warning") .. "basic steps|r" end
	local otherIds = BP.OtherSetIds and BP.OtherSetIds()
	if otherIds and otherIds[id] then extra = extra .. "  ·  |c" .. BP.Hex("npc") .. "both sets|r" end
	if e.bundle then
		extra = extra .. "  ·  " .. BP.InlineIcon("layers", 12, "npc") .. " |c" .. BP.Hex("npc") .. "with " .. (#e.bundle.members - 1) .. " more|r"
	end
	if e.setLoss and not e.have then
		extra = extra .. "  ·  |c" .. BP.Hex("warning") .. "leaves " .. e.setLoss.name .. ": " .. e.setLoss.from .. " to " .. e.setLoss.to .. " pieces|r"
	end
	if yours then extra = "" end
	local pinnedHere = e.why == "pinned"
	r.src:SetText(yours and (pinnedHere and colored("accent", "Pinned: right-click to unpin and let the plan compare")
		or colored("success", "You have it: nothing in your settings beats it")) or (sourceText(e.src) .. extra))
	local pct = math.floor((e.pct or 1) * 100 + 0.5)
	local pctText = pct .. "%"
	if e.pick.linePct and #e.pick.linePct > 1 then
		local parts = {}
		for _, v in ipairs(e.pick.linePct) do parts[#parts + 1] = tostring(math.floor(v * 100 + 0.5)) end
		pctText = table.concat(parts, " · ")
	end
	-- Plain coloured figures: a filled chip per column made every row a block of colour.
	r.pct:Set(pctText, pct >= BP.Settings().minPct and "success" or "warning", 0)
	if e.src then
		local secs = BP.PickSeconds(e)
		local tier = BP.EffortTier(secs)
		-- The time, coloured by its effort (the tooltip names it).
		local label = (e.added and not e.marginal) and ("+" .. BP.EffortText(secs):gsub("^~", "") .. " shared") or BP.EffortText(secs)
		-- A grind first (reputation, PvP rank, skill-ups) or anything long: our estimate.
		if not (e.added and not e.marginal) and BP.IsEstimate(e.src, secs) then
			label = BP.EffortText(secs) .. " est."
		end
		-- A raid drop: raids lock for the week, so its time is weeks of runs.
		-- A raid drop: luck, shared with the raid (the tooltip says how).
		if e.src.weeks and e.src.weeks > 1 then
			r.effort:Set("raid drop · luck", "warning", 0.08)
		else
			-- Calm: quick in green, the rest plain, long in amber (red read as an error).
			r.effort:Set(label, tier == "low" and "success" or tier == "medium" and "textDim" or "warning", 0.06)
		end
	end
	if yours then r.pct:Hide(); r.effort:Hide(); r.go:Hide() end -- (figures for getting it: nothing to get)
	if e.have then
		r.gain:SetText(e.inBags and "owned" or "have"); r.gain:SetTextColor(BP.Color(e.inBags and "success" or "textMuted"))
	elseif (e.value or 0) > 0 and e.gains and e.gain ~= nil then
		r.gain:SetText(BP.GainText(e, true)); r.gain:SetTextColor(BP.Color(e.small and "textMuted" or "success"))
	end
	if e.why == "wish" then r.flag:SetText(inlineIcon("star", 14, "accent"))
	elseif e.why == "pinned" then r.flag:SetText(inlineIcon("lock", 13, "accent"))
	end
	local later = plan and plan.limited and e.order == nil and not e.have
	r:SetAlpha((later or e.small) and 0.45 or (e.have and not e.chase) and 0.6 or 1)
	if later then r.effort:Set(e.overGold and "Over budget" or "Another day", "textMuted") end
	if e.small then r.effort:Set(e.passedBy and "Outdone" or ("Under " .. (plan and plan.minUpgrade or BP.Settings().minUpgrade or 0) .. "%"), "textMuted") end
	-- Names arrive late for uncached items.
	if not (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) and Item and Item.CreateFromItemID then
		Item:CreateFromItemID(id):ContinueOnItemLoad(function()
			if r.entry == e then r.name:SetText(itemName(id)); r.name:SetTextColor(itemColor(id)); r.icon:SetTexture(itemIcon(id)) end
		end)
	end
end

---------------------------------------------------------------------------
-- Scroll area (wheel + a thin thumb, Polestar style)
---------------------------------------------------------------------------

local function scrollArea(parent)
	local sf = CreateFrame("ScrollFrame", nil, parent)
	local child = CreateFrame("Frame", nil, sf)
	child:SetSize(1, 1)
	sf:SetScrollChild(child)
	sf.child = child
	local thumb = sf:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(1, 1, 1, 0.18)
	thumb:SetWidth(3)
	sf.thumb = thumb
	function sf:UpdateThumb()
		local h, ch = self:GetHeight(), child:GetHeight()
		if ch <= h + 1 then thumb:Hide() return end
		local th = math.max(24, h * h / ch)
		local y = (h - th) * (self:GetVerticalScroll() / (ch - h))
		thumb:SetHeight(th)
		thumb:ClearAllPoints()
		thumb:SetPoint("TOPRIGHT", self, "TOPRIGHT", -2, -y)
		thumb:Show()
	end
	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(self, d)
		local max = math.max(0, child:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - d * 48)))
		self:UpdateThumb()
	end)
	sf:SetScript("OnSizeChanged", function(self, w) child:SetWidth(w); self:UpdateThumb() end)
	return sf
end

---------------------------------------------------------------------------
-- Checklist tab: what the plan takes (Checklist.lua), then the class's
-- hand-written notes, when there are any (guides/<CLASS>.md)
---------------------------------------------------------------------------


local function money(copper) return BP.Money(copper) end

local function icon(id, size)
	return "|T" .. tostring(itemIcon(id)) .. ":" .. (size or 14) .. ":" .. (size or 14) .. ":0:0:64:64:5:59:5:59|t"
end

local function standingLabel(v)
	if type(v) == "number" then return _G["FACTION_STANDING_LABEL" .. v] or tostring(v) end
	return tostring(v or "")
end

-- The Checklist page, in the Dungeons tab's look: a strip of totals, then
-- sections (a glyph, the title, a count at the right, a hairline) of
-- two-line rows (a framed icon or a glyph in the gutter, the name over a
-- muted line, values at the right). Pooled: drawn again on every change.
local G_INSET, G_GUTTER, G_TEXT, G_ROW, G_HEAD = 16, 16, 58, 40, 32

local function guideWash(t, a) t:SetColorTexture(1, 1, 1, a); return t end

local function guideHead(page)
	page.headN = (page.headN or 0) + 1
	page.heads = page.heads or {}
	local h = page.heads[page.headN]
	if not h then
		local child = page.scroll.child
		h = CreateFrame("Frame", nil, child)
		h:SetHeight(G_HEAD)
		h.glyph = h:CreateTexture(nil, "ARTWORK")
		h.glyph:SetSize(14, 14); h.glyph:SetPoint("LEFT", G_GUTTER + 2, 0)
		h.label = text(h, "label", "text")
		h.label:SetPoint("LEFT", G_TEXT - 18, 0)
		h.count = text(h, "number", "textMuted", "RIGHT")
		h.count:SetPoint("RIGHT", -G_INSET, 0)
		h.rule = guideWash(h:CreateTexture(nil, "ARTWORK"), 0.08)
		h.rule:SetHeight(1)
		h.rule:SetPoint("BOTTOMLEFT", G_INSET, 0); h.rule:SetPoint("BOTTOMRIGHT", -G_INSET, 0)
		page.heads[page.headN] = h
	end
	return h
end

local function guideRow(page)
	page.rowN = (page.rowN or 0) + 1
	page.grows = page.grows or {}
	local r = page.grows[page.rowN]
	if not r then
		local child = page.scroll.child
		r = CreateFrame("Button", nil, child)
		r:SetHeight(G_ROW)
		r.hl = guideWash(r:CreateTexture(nil, "HIGHLIGHT"), 0.05)
		r.hl:SetAllPoints()
		-- A tick box (shopping rows), then the icon (framed) or a glyph.
		r.box = CreateFrame("Frame", nil, r)
		r.box:SetSize(14, 14); r.box:SetPoint("LEFT", G_INSET - 2, 0)
		r.boxBg = tex(r.box, "BACKGROUND", "panelAlt"); r.boxBg:SetAllPoints()
		BP.Border(r.box, 1, 1, 1, 0.25)
		r.check = r.box:CreateTexture(nil, "ARTWORK")
		r.check:SetSize(12, 12); r.check:SetPoint("CENTER"); r.check:SetTexture(MEDIA .. "check")
		r.frame = CreateFrame("Frame", nil, r)
		r.frame:SetSize(28, 28)
		r.icon = r.frame:CreateTexture(nil, "ARTWORK")
		r.icon:SetPoint("TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.glyph = r:CreateTexture(nil, "ARTWORK")
		r.glyph:SetSize(16, 16)
		r.name = text(r, "body", "text")
		r.name:SetWordWrap(false)
		r.sub = text(r, "small", "textMuted")
		r.sub:SetWordWrap(false)
		r.right = text(r, "number", "textDim", "RIGHT")
		r.right:SetPoint("RIGHT", -G_INSET, 0)
		r.mid = text(r, "small", "textMuted", "RIGHT")
		r.mid:SetPoint("RIGHT", -(G_INSET + 110), 0)
		r.search = pill(r, "Search", function(self)
			local m = self:GetParent().mat
			local M = Polestar and Polestar.Materials
			if m and M and M.Search then M.Search(m.item, m.left) end
		end, 60)
		r.search:SetHeight(20)
		r.search:SetPoint("RIGHT", -(G_INSET + 210), 0)
		r:RegisterForClicks("LeftButtonUp")
		r:SetScript("OnClick", function(self) if self.onClick then self.onClick(self) end end)
		r:SetScript("OnEnter", function(self)
			if not self.tip then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			self.tip(GameTooltip)
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		page.grows[page.rowN] = r
	end
	r.onClick, r.tip, r.mat = nil, nil, nil
	r.box:Hide(); r.frame:Hide(); r.glyph:Hide(); r.search:Hide()
	r.right:SetText(""); r.mid:SetText(""); r.sub:SetText("")
	r:SetAlpha(1)
	return r
end

-- A row's leading picture: an item (framed in its quality's colour), or a glyph.
local function rowItem(r, id, ticked)
	local x = G_GUTTER
	if r.box:IsShown() then x = G_INSET + 20 end
	r.frame:ClearAllPoints(); r.frame:SetPoint("LEFT", x, 0)
	r.icon:SetTexture(itemIcon(id))
	r.icon:SetDesaturated(ticked and true or false)
	local qr, qg, qb = itemColor(id)
	BP.Border(r.frame, qr, qg, qb, ticked and 0.3 or 0.8)
	r.frame:Show()
	r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", r.frame, "TOPRIGHT", 12, 1); r.name:SetPoint("RIGHT", -(G_INSET + 230), 0)
	r.sub:ClearAllPoints(); r.sub:SetPoint("BOTTOMLEFT", r.frame, "BOTTOMRIGHT", 12, -1); r.sub:SetPoint("RIGHT", -(G_INSET + 230), 0)
end
local function rowGlyph(r, glyph, color)
	r.glyph:ClearAllPoints(); r.glyph:SetPoint("LEFT", G_GUTTER + 6, 0)
	r.glyph:SetTexture(MEDIA .. glyph); r.glyph:SetVertexColor(BP.Color(color or "textDim"))
	r.glyph:Show()
	r.name:ClearAllPoints(); r.name:SetPoint("TOPLEFT", G_TEXT - 18, -5); r.name:SetPoint("RIGHT", -(G_INSET + 230), 0)
	r.sub:ClearAllPoints(); r.sub:SetPoint("BOTTOMLEFT", G_TEXT - 18, 6); r.sub:SetPoint("RIGHT", -(G_INSET + 230), 0)
end

-- The strip of totals: a tile each (a big number over its caption).
local function guideTiles(page, y, tiles)
	page.tiles = page.tiles or {}
	local child = page.scroll.child
	local w = (page.scroll:GetWidth() or 600) - 2 * G_INSET
	local n = #tiles
	local tw = (w - (n - 1) * 8) / n
	for i, t in ipairs(tiles) do
		local tile = page.tiles[i]
		if not tile then
			tile = CreateFrame("Frame", nil, child)
			tile:SetHeight(58)
			tile.bg = tex(tile, "BACKGROUND", "panelAlt"); tile.bg:SetAllPoints()
			tile.value = text(tile, "display", "text")
			tile.value:SetPoint("TOPLEFT", 12, -10)
			tile.caption = text(tile, "small", "textMuted")
			tile.caption:SetPoint("BOTTOMLEFT", 12, 9)
			page.tiles[i] = tile
		end
		tile:ClearAllPoints(); tile:SetPoint("TOPLEFT", G_INSET + (i - 1) * (tw + 8), y); tile:SetWidth(tw)
		tile.value:SetText(t[1]); tile.value:SetTextColor(BP.Color(t[3] or "text"))
		tile.caption:SetText(t[2])
		tile:Show()
	end
	for i = n + 1, #page.tiles do page.tiles[i]:Hide() end
	return y - 58 - 10
end

local function renderGuide(page)
	if not page.scroll then return end -- not built yet
	local child = page.scroll.child
	for _, r in ipairs(page.regions or {}) do r:Hide() end
	for _, r in ipairs(page.grows or {}) do r:Hide() end
	for _, h in ipairs(page.heads or {}) do h:Hide() end
	for _, t in ipairs(page.tiles or {}) do t:Hide() end
	if page.auctionator then page.auctionator:Hide() end
	if page.chainBar then page.chainBar:Set(nil) end
	page.regions, page.rowN, page.headN = {}, 0, 0
	local width = page.scroll:GetWidth() - 16
	local y = -G_INSET
	local function add(role, color, s, indent, gap)
		local fs = child:CreateFontString(nil, "OVERLAY")
		BP.Font(fs, role)
		fs:SetTextColor(BP.Color(color))
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
		fs:SetWidth(width - (indent or 0) - G_INSET)
		fs:SetPoint("TOPLEFT", G_INSET + (indent or 0), y - (gap or 0))
		fs:SetText(s)
		y = y - (gap or 0) - fs:GetStringHeight() - 4
		page.regions[#page.regions + 1] = fs
		return fs
	end
	local function head(glyph, title, count, countColor)
		y = y - 10
		local h = guideHead(page)
		h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, y); h:SetPoint("RIGHT", child, "RIGHT", 0, 0)
		h.glyph:SetTexture(MEDIA .. glyph); h.glyph:SetVertexColor(BP.Color("textDim"))
		h.label:SetText(title)
		h.count:SetText(count or ""); h.count:SetTextColor(BP.Color(countColor or "textMuted"))
		h:Show()
		y = y - G_HEAD - 2
	end
	local function place(r)
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, y); r:SetPoint("RIGHT", child, "RIGHT", 0, 0)
		-- No second line: the name centred on the row.
		if (r.sub:GetText() or "") == "" then
			local _, rel, p2, x = r.name:GetPoint(1)
			if rel then
				r.name:ClearAllPoints()
				r.name:SetPoint("LEFT", rel, (p2 == "TOPRIGHT" and "RIGHT") or "LEFT", x or 0, 0)
				r.name:SetPoint("RIGHT", -(G_INSET + 230), 0)
			end
		end
		r:Show()
		y = y - G_ROW
	end

	-------------------------------------------------------------------
	-- Your class's Tier 0.5 chain (drawn under the totals, or alone).
	local function chainSection()
		-- Your class's Tier 0.5 chain, while you're in it (or the plan picks a
		-- piece of it): every step, the next one in full, from Polestar's guide.
		local chain = BP.Sets and BP.Sets.Chain and BP.Sets.Chain()
		local planT05 = false
		for _, e in ipairs(plan and plan.slots or {}) do
			if e.pick and not e.have and BP.Forever and BP.Forever.T05 and BP.Forever.T05[e.pick.id] then planT05 = true end
		end
		if chain and chain.total > 0 and ((chain.started and not chain.finished) or planT05) then
			local st = BP.Settings()
			head("qol-upgrade", "Tier 0.5: " .. chain.title, string.format("%d of %d steps done", chain.done, chain.total),
				chain.finished and "success" or "accent")
			-- How far along: a bar (60 dots were a wall).
			page.chainBar = page.chainBar or progressBar(child, 6)
			local bar = page.chainBar
			bar.track:ClearAllPoints()
			bar.track:SetPoint("TOPLEFT", G_INSET, y - 4)
			bar.track:SetWidth(math.max(40, width - 2 * G_INSET))
			bar:Set(chain.total > 0 and chain.done / chain.total or 0, chain.finished and "success" or "accent")
			y = y - 14
			local nx = chain.nextAt and chain.steps[chain.nextAt]
			if nx then
				add("body", "accent", "Next: " .. nx.title .. (nx.zone and colored("textMuted", "  ·  " .. nx.zone) or "")
					.. (nx.group and colored("warning", "  ·  group of " .. nx.group) or ""), 0, 6)
				if nx.note and nx.note ~= "" then add("small", "textDim", BP.ShortNote(nx.note), 14, 2) end
				for _, g in ipairs(nx.goals) do
					local mark = g.done and inlineIcon("check", 10, "success") or inlineIcon("ring", 10, "textMuted")
					local counts = (g.need and g.need > 1) and string.format("  %d/%d", math.min(g.have or 0, g.need), g.need) or ""
					local line = mark .. "  " .. g.text .. counts
						.. (g.from and not g.done and colored("textMuted", "  ·  from " .. g.from) or "")
						.. (g.warn and colored("warning", "  ·  " .. g.warn) or "")
					add("small", g.done and "textMuted" or "text", line, 14, 2)
				end
				-- What comes after, by name.
				local after = {}
				for i = chain.nextAt + 1, math.min(#chain.steps, chain.nextAt + 4) do after[#after + 1] = chain.steps[i].title end
				if #after > 0 then add("small", "textMuted", "Then: " .. table.concat(after, "  ·  "), 14, 6) end
			end
			-- Every step, on demand.
			local r = guideRow(page)
			rowGlyph(r, st.chainAll and "chevron-down" or "chevron-right", "accent")
			r.name:SetText(st.chainAll and "Hide the steps" or ("All " .. chain.total .. " steps"))
			r.name:SetTextColor(BP.Color("accent"))
			r.onClick = function() st.chainAll = not st.chainAll or nil; renderGuide(page) end
			place(r)
			local g = guideRow(page)
			rowGlyph(g, "icon-goto", "accent")
			g.name:SetText("Open Polestar's guide for the chain")
			g.name:SetTextColor(BP.Color("accent"))
			g.onClick = function() if BP.OpenPolestarGuide then BP.OpenPolestarGuide(chain.gid) end end
			place(g)
			if st.chainAll then
				for i, e in ipairs(chain.steps) do
					local mark = e.state == "done" and inlineIcon("check", 10, "success") or e.state == "next" and inlineIcon("chevron-right", 10, "accent")
						or inlineIcon("ring", 10, "textMuted")
					add("small", e.state == "done" and "textMuted" or e.state == "next" and "accent" or "text",
						mark .. "  " .. i .. ". " .. e.title .. (e.zone and colored("textMuted", "  ·  " .. e.zone) or "")
						.. (e.group and e.state ~= "done" and colored("warning", "  ·  group") or ""), 14, 1)
				end
			end
			y = y - 8
		end
	end

	-------------------------------------------------------------------
	-- The plan's checklist
	local data = BP.Checklist(plan)
	if not data then
		add("display", "text", "Nothing to check yet", 0, 16)
		add("note", "textDim", "Press Optimize on the Plan tab: this page then lists the money, materials, reputations, professions and dungeons your picks take.", 0, 4)
		y = y - 10
		chainSection()
	elseif #data.items == 0 then
		add("display", "text", "Nothing left to chase", 0, 16)
		add("note", "textDim", "Every slot is already as good as these choices allow. Try a higher target level, more effort or more kinds of content.", 0, 4)
		y = y - 10
		chainSection()
	else
		local cash = data.money
		local total = cash.vendor + cash.ah
		add("display", "text", "Checklist", 0, 0)
		add("note", "textMuted", string.format("Everything your plan takes, level %d  ·  %s", plan.target, BP.PlanEffortText(plan)), 0, 0)
		y = y - 10
		-- Reputations, one a faction and standing (the plan can name one twice).
		local reps, seenRep = {}, {}
		for _, r in ipairs(data.reps) do
			local k = tostring(r.faction or r.name) .. ":" .. tostring(r.standing)
			if not seenRep[k] then seenRep[k] = { r = r, items = {} }; reps[#reps + 1] = seenRep[k] end
			local items = seenRep[k].items
			local dup = false
			for _, id in ipairs(items) do if id == r.id then dup = true end end
			if not dup then items[#items + 1] = r.id end
		end
		y = guideTiles(page, y, {
			{ tostring(#data.items), #data.items == 1 and "item to get" or "items to get" },
			{ BP.EffortText(plan.seconds or data.seconds), "of play, about" },
			{ total > 0 and money(total) or "none", cash.unpriced > 0 and (cash.unpriced .. " not priced yet") or "gold, known so far", total > 0 and "text" or "success" },
			{ tostring(#reps), #reps == 1 and "reputation to earn" or "reputations to earn" },
		})
		chainSection()

		-- Quests to have before your runs: each dungeon's, what's in your log,
		-- what to pick up first (and from whom), what opens later.
		local qb = BP.QuestsBeforeRuns and BP.QuestsBeforeRuns(plan)
		if qb and #qb.places > 0 then
			local anyQ = false
			for _, pl in ipairs(qb.places) do if #pl.quests > 0 then anyQ = true end end
			if anyQ then
				head("icon-accept", "Quests to have before your runs",
					(qb.open > 0 and (qb.open .. " to pick up") or "none to pick up now") .. (qb.log > 0 and ("  ·  " .. qb.log .. " in your log") or ""),
					qb.open > 0 and "warning" or "success")
				add("small", "textMuted", "Take these before you go in, so one run does them all. Later ones open after an earlier step: done in order.", G_TEXT - G_INSET - 18, 2)
				y = y - 4
				local LABEL = { log = "in your log", open = "pick up", later = "later" }
				local COLOR = { log = "success", open = "warning", later = "textMuted" }
				local GLYPH = { log = "check", open = "icon-accept", later = "ring" }
				for _, pl in ipairs(qb.places) do
					if #pl.quests > 0 then
						local r = guideRow(page)
						rowGlyph(r, pl.kind == "raid" and "icon-elite" or pl.kind == "world" and "icon-explore" or "icon-dungeon",
							pl.kind == "raid" and "danger" or pl.kind == "world" and "place" or "npc")
						r.name:SetText(pl.name)
						r.name:SetTextColor(BP.Color("text"))
						-- Quests that open later: one line under the place, not a row each.
						local later = {}
						for _, qe in ipairs(pl.quests) do if qe.state == "later" then later[#later + 1] = qe end end
						local what = pl.kind == "world" and "quests outside dungeons" or (pl.runs and "a run your plan makes" or "its quests")
						if #later > 0 then
							local names = {}
							for _, qe in ipairs(later) do names[#names + 1] = qe.title end
							what = what .. "  ·  later: " .. table.concat(names, ", ")
						end
						r.sub:SetText(what)
						r.right:SetText(pl.now > 0 and (pl.now .. " now") or "later")
						r.right:SetTextColor(BP.Color(pl.now > 0 and "text" or "textMuted"))
						r.tip = #later > 0 and function(tt)
							tt:AddLine(pl.name)
							tt:AddLine("Open after an earlier step of their chain:", 0.8, 0.8, 0.8, true)
							for _, qe in ipairs(later) do
								tt:AddDoubleLine(qe.title, qe.giver and (qe.giver .. (qe.zone and (", " .. qe.zone) or "")) or (qe.zone or ""), 0.7, 0.7, 0.7, 0.5, 0.5, 0.5)
							end
						end or nil
						place(r)
						for _, qe in ipairs(pl.quests) do if qe.state ~= "later" then
							local qr = guideRow(page)
							rowGlyph(qr, GLYPH[qe.state], COLOR[qe.state])
							qr.glyph:ClearAllPoints(); qr.glyph:SetPoint("LEFT", G_GUTTER + 30, 0)
							qr.name:ClearAllPoints(); qr.name:SetPoint("TOPLEFT", G_TEXT + 6, -5); qr.name:SetPoint("RIGHT", -(G_INSET + 230), 0)
							qr.sub:ClearAllPoints(); qr.sub:SetPoint("BOTTOMLEFT", G_TEXT + 6, 6); qr.sub:SetPoint("RIGHT", -(G_INSET + 230), 0)
							qr.name:SetText(qe.title)
							qr.name:SetTextColor(BP.Color(qe.state == "later" and "textMuted" or "quest"))
							local who = qe.giver and ("from " .. qe.giver .. (qe.zone and (", " .. qe.zone) or "")) or (qe.zone or "")
							local fors = {}
							for _, pid in ipairs(qe.picks) do fors[#fors + 1] = itemName(pid) end
							qr.sub:SetText((qe.state == "log" and "in your log" or who) .. "  ·  for " .. table.concat(fors, ", "))
							qr.right:SetText(LABEL[qe.state]); qr.right:SetTextColor(BP.Color(COLOR[qe.state]))
							qr.quest = qe
							qr.onClick = function(self)
								local q = self.quest
								if q and BP.PointAtQuest then BP.PointAtQuest(q.id, q.state, q.giver or q.title) end
							end
							qr.tip = function(tt)
								local q = qr.quest
								tt:AddLine(q.title)
								tt:AddLine(q.state == "log" and "In your quest log." or q.state == "open" and ("Take it " .. who .. ".")
									or "Opens after an earlier step of its chain.", 0.8, 0.8, 0.8, true)
								tt:AddLine("Click: Polestar's arrow to " .. (q.state == "log" and "where it's done or handed in" or "its giver") .. ".", 0.5, 0.5, 0.5, true)
							end
							place(qr)
						end end
					end
				end
			end
		end

		-- Currencies the plan's vendor picks take (Pix Xizzix's Reals): how
		-- many in all against what you hold, what for, how they're earned, and
		-- Guide me to the vendor.
		page.curGuides = page.curGuides or {}
		for _, b in ipairs(page.curGuides) do b:Hide() end
		for ci, cur in ipairs(data.currencies or {}) do
			local held = BP.Holding and BP.Holding(cur.id, cur.name) or 0
			local left = math.max(0, cur.total - held)
			head("icon-vendor", cur.name, left == 0 and "you have enough" or (left .. " to go"), left == 0 and "success" or "warning")
			if cur.how then add("small", "textMuted", "Earned " .. cur.how .. ".", G_TEXT - G_INSET - 18, 2); y = y - 4 end
			local r = guideRow(page)
			rowItem(r, cur.id, left == 0)
			r.name:SetText((cur.vendor or "The vendor") .. (cur.zone and (", " .. cur.zone) or ""))
			r.name:SetTextColor(BP.Color("npc"))
			local fors = {}
			for _, it in ipairs(cur.items) do fors[#fors + 1] = itemName(it.id) .. " " .. it.n .. (it.guess and "?" or "") end
			r.sub:SetText("for " .. table.concat(fors, ", ") .. (cur.guess and colored("textMuted", "  ·  ? a guess: open his window once") or ""))
			r.right:SetText(string.format("%d / %d", math.min(held, cur.total), cur.total))
			r.right:SetTextColor(BP.Color(left == 0 and "success" or "warning"))
			r.cur = cur
			r.onClick = function(self)
				local c = self.cur
				local Nav = Polestar and Polestar.Nav and Polestar.Nav.API
				if c.map and c.x and c.y and Nav and Nav.Navigate and Nav.Navigate("BiSPath", c.map, c.x, c.y, c.vendor or c.name) then
					BP.Print("Polestar's arrow: " .. tostring(c.vendor or c.name) .. (c.zone and (", " .. c.zone) or ""))
				end
			end
			r.tip = function(tt)
				tt:AddLine(cur.name)
				tt:AddDoubleLine("Your plan needs", tostring(cur.total), 0.7, 0.7, 0.7, 1, 1, 1)
				tt:AddDoubleLine("You hold", tostring(held), 0.7, 0.7, 0.7, 1, 1, 1)
				for _, it in ipairs(cur.items) do tt:AddDoubleLine(itemName(it.id), it.n .. (it.guess and " (a guess)" or ""), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8) end
				tt:AddLine("Click: Polestar's arrow to " .. tostring(cur.vendor or "the vendor") .. ".", 0.5, 0.5, 0.5, true)
			end
			place(r)
			-- Guide me: Polestar's guide to the first item, from this vendor.
			local b = page.curGuides[ci]
			if not b then
				b = pill(child, "Guide me", function(self)
					local c = self.cur
					local first = c and c.items[1]
					if first and BP.Tracker and BP.Tracker.ZoneGuide then
						BP.Tracker.ZoneGuide({ item = first.id, title = c.vendor, npcName = c.vendor, spot = c.map and { map = c.map, x = c.x, y = c.y } or nil })
					end
				end)
				page.curGuides[ci] = b
			end
			b.cur = cur
			b.label:SetText("Guide me to " .. tostring(cur.vendor or "the vendor"))
			b:SetWidth(b.label:GetStringWidth() + 32)
			b:ClearAllPoints(); b:SetPoint("TOPLEFT", G_TEXT - 18, y - 2); b:Show()
			y = y - 34
		end

		-- The shopping list: a section a way of getting things, rows you
		-- can tick, ticked by themselves once your bags, bank and mail hold enough.
		BP.RefreshMaterials(data)
		local M = Polestar and Polestar.Materials
		local ahOpen = M and M.CanSearch and pcall(M.CanSearch) and M.CanSearch()
		local LISTS = {
			{ key = "ah", title = "Auction House", glyph = "icon-buy", hint = "Nothing drops or sells these: buy them, or gather or craft them yourself." },
			{ key = "vendor", title = "Vendors", glyph = "icon-vendor" },
			{ key = "loot", title = "Picked up along the way", glyph = "icon-collect", hint = "These drop while you do the quests and runs: no need to buy them." },
			{ key = "quest", title = "Quest rewards", glyph = "icon-accept", hint = "Only quests give these (the auction house won't have them): Silithus's Cenarion Hold quests for its badges." },
		}
		local any = false
		for _, list in ipairs(LISTS) do
			local mats, left, cost = {}, 0, 0
			for _, m in ipairs(data.materials) do
				if m.list == list.key then
					mats[#mats + 1] = m
					if not m.done then left = left + 1; cost = cost + (m.cost or 0) end
				end
			end
			if #mats > 0 then
				any = true
				head(list.glyph, list.title, (left == 0) and "all set" or (left .. " of " .. #mats .. " to get" .. ((cost > 0 and list.key ~= "loot" and list.key ~= "quest") and ("  ·  " .. money(cost)) or "")),
					left == 0 and "success" or "textMuted")
				if list.hint then add("small", "textMuted", list.hint, G_TEXT - G_INSET - 18, 2); y = y - 4 end
				if list.key == "ah" and left > 0 and M and M.ToAuctionator and Auctionator then
					local b = page.auctionator
					if not b then
						b = pill(child, "Auctionator shopping list", function()
							local d = BP.Checklist(plan)
							local out = {}
							for _, m in ipairs(d and d.materials or {}) do
								if m.list == "ah" and not m.done then out[#out + 1] = { item = m.item, name = m.name or itemName(m.item), count = m.left } end
							end
							if M.ToAuctionator("BiS Path", out) then BP.Print("Sent " .. #out .. " items to Auctionator's shopping list \"BiS Path\".") end
						end)
						page.auctionator = b
					end
					b:ClearAllPoints(); b:SetPoint("TOPLEFT", G_TEXT - 18, y - 2); b:Show()
					y = y - 30
				end
				for _, m in ipairs(mats) do
					local r = guideRow(page)
					r.mat = m
					r.box:Show()
					r.check:SetShown(m.done); r.check:SetVertexColor(BP.Color("success"))
					rowItem(r, m.item, m.done)
					r.name:SetText(m.name or itemName(m.item))
					r.name:SetTextColor(BP.Color(m.done and "textMuted" or "text"))
					local sub
					if m.cost and m.cost > 0 and not m.done then sub = money(m.cost)
					elseif list.key == "loot" and m.ahEach and not m.done then sub = "or " .. money(m.ahEach * m.left) .. " at the Auction House"
					elseif not m.done and list.key == "quest" then sub = "from quests: not sold"
					elseif not m.done and list.key ~= "loot" then sub = "no price yet: search it once at the Auction House" end
					r.sub:SetText(sub or (m.done and "in your bags" or ""))
					r.right:SetText(string.format("%d / %d", math.min(m.have, m.count), m.count))
					r.right:SetTextColor(BP.Color(m.done and "success" or "warning"))
					r.search:SetShown(list.key ~= "vendor" and list.key ~= "quest" and not m.done and ahOpen and true or false)
					r.onClick = function(self)
						if IsModifiedClick("CHATLINK") then
							BP.LinkInChat(self.mat.item)
							return
						end
						local s2 = BP.Settings()
						s2.shopDone = s2.shopDone or {}
						s2.shopDone[self.mat.item] = (not s2.shopDone[self.mat.item]) or nil
						renderGuide(page)
					end
					r.tip = function(tt)
						tt:SetItemByID(m.item)
						tt:AddLine(" ")
						tt:AddDoubleLine("You hold", string.format("%d of %d", math.min(m.have, m.count), m.count), 0.7, 0.7, 0.7, 1, 1, 1)
						if m.ahEach then tt:AddDoubleLine("Auction House", money(m.ahEach) .. " each", 0.7, 0.7, 0.7, 1, 1, 1) end
						tt:AddLine(m.ticked and "Ticked by hand: click to untick" or "Click to tick it off by hand", 0.6, 0.6, 0.6)
					end
					r:SetAlpha(m.done and 0.75 or 1)
					place(r)
				end
			end
		end
		if not any then
			head("icon-buy", "Shopping list", "nothing to buy", "success")
			add("small", "textMuted", "Nothing to buy or gather: the quests and drops cover it.", G_TEXT - G_INSET - 18, 4)
		end

		-- Enchants: on what you'll keep (a slot you have the pick for) with
		-- none on it, the best scroll for your spec (FLBiS's score).
		local enchList, enchGold = {}, 0
		if BP.Enchants then enchList, enchGold = BP.Enchants.ToGet(plan) end
		if #enchList > 0 then
			head("sparkle", "Enchants", #enchList .. (#enchList == 1 and " slot" or " slots") .. (enchGold > 0 and ("  ·  " .. money(enchGold)) or ""), "warning")
			add("small", "textMuted", "On gear you'll keep. Scrolls sell at the Auction House, or an enchanter puts them on.", G_TEXT - G_INSET - 18, 2)
			y = y - 4
			for _, it in ipairs(enchList) do
				local b = it.slot.best
				local r = guideRow(page)
				rowItem(r, b.id)
				local label = it.key
				for _, sd in ipairs(BP.SLOTS or {}) do if sd.key == it.key then label = sd.label end end
				r.name:SetText(label .. ":  " .. b.what)
				r.sub:SetText(colored("textMuted", b.name))
				r.right:SetText(b.price and money(b.price) or colored("textMuted", "price unknown"))
				r.search:SetShown(ahOpen and true or false)
				r.mat = { item = b.id, left = 1 } -- (the search button's)
				r.onClick = function()
					if IsModifiedClick("CHATLINK") then BP.LinkInChat(b.id) return end
					if ahOpen and M and M.Search then M.Search(b.id, 1) end
				end
				r.tip = function(tt)
					tt:SetItemByID(b.id)
					tt:AddLine(" ")
					tt:AddLine("BiS Path: the best enchant for your " .. label:lower() .. " by your spec's score (Forever Leveling BiS)", BP.Color("accent"))
					if ahOpen then tt:AddLine("Click: search the Auction House", 0.6, 0.6, 0.6) end
				end
				place(r)
			end
		end

		if #reps > 0 then
			head("icon-rep", "Reputation", #reps .. (#reps == 1 and " faction" or " factions"))
			for _, e in ipairs(reps) do
				local rp = e.r
				local r = guideRow(page)
				rowGlyph(r, "icon-rep", "accent")
				local cur
				if rp.faction and GetFactionInfoByID then
					local _, _, standing = GetFactionInfoByID(rp.faction)
					if standing then cur = standingLabel(standing) end
				end
				local _, guideTitle = BP.RepGuide(rp.faction, rp.name)
				r.name:SetText(rp.name or "?")
				local names = {}
				for _, id in ipairs(e.items) do names[#names + 1] = itemName(id) end
				r.sub:SetText("for " .. table.concat(names, ", ") .. (rp.stage and (" (" .. rp.stage .. ")") or "")
					.. (guideTitle and ("  ·  Polestar: \"" .. guideTitle .. "\"") or ""))
				r.right:SetText((cur and (cur .. "  ›  ") or "") .. standingLabel(rp.standing))
				r.right:SetTextColor(BP.Color("accent"))
				place(r)
			end
		end
		local WAR = { centaur = "Desolace's centaur clans", pirates = "The Bloodsail Buccaneers and the goblin towns" }
		for _, c in ipairs(plan.conflicts or {}) do
			add("small", "warning", (WAR[c.war] or c.war) .. ": planned for the " .. c.keep:gsub("^%l", string.upper)
				.. "; picks needing the " .. c.drop:gsub("^%l", string.upper) .. " were changed (you can only climb with one side).", G_TEXT - G_INSET - 18, 4)
		end

		local profs = {}
		for _, p in pairs(data.profs) do profs[#profs + 1] = p end
		if #profs > 0 then
			head("icon-craft", "Professions", #profs .. (#profs == 1 and " profession" or " professions"))
			for _, p in ipairs(profs) do
				local mine = p.name and BP.HasProfession(p.name)
				local r = guideRow(page)
				rowGlyph(r, "icon-skill", mine and "success" or "textDim")
				r.name:SetText((p.name or "?") .. (p.level > 0 and (" " .. p.level) or ""))
				r.sub:SetText(mine and "yours" or "not yours: ask a crafter, or buy the item on the Auction House")
				r.right:SetText(mine and "yours" or "a crafter"); r.right:SetTextColor(BP.Color(mine and "success" or "textMuted"))
				place(r)
			end
		end

		local groups = {}
		for _, g in pairs(data.groups) do groups[#groups + 1] = g end
		table.sort(groups, function(a, b) return a.name < b.name end)
		if plan.bundles and #plan.bundles > 0 then
			head("layers", "Bundled runs", "time saved by doing them together")
			for _, b in ipairs(plan.bundles) do
				local names = {}
				for _, en in ipairs(b.members) do names[#names + 1] = itemName(en.pick.id) end
				local r = guideRow(page)
				rowGlyph(r, "icon-dungeon", "npc")
				r.name:SetText(b.name or "?")
				r.sub:SetText(#b.members .. " items: " .. table.concat(names, ", "))
				r.mid:SetText(string.format("~%d %s together, ~%d apart", math.ceil(b.runs), b.kills and "kills" or "runs", math.ceil(b.runsAlone)))
				r.right:SetText(BP.EffortText(b.seconds) .. "  not " .. BP.EffortText(b.alone))
				r.right:SetTextColor(BP.Color("success"))
				place(r)
			end
		end
		if #groups > 0 or #data.elites > 0 then
			head("icon-group", "Groups to find", (#groups + #data.elites) .. " to group for")
			for _, g in ipairs(groups) do
				local names = {}
				for _, id in ipairs(g.items) do names[#names + 1] = itemName(id) end
				local r = guideRow(page)
				rowGlyph(r, g.kind == "raid" and "icon-elite" or "icon-dungeon", g.kind == "raid" and "danger" or "npc")
				r.name:SetText(g.name)
				r.sub:SetText(table.concat(names, ", "))
				r.right:SetText(g.kind == "raid" and "raid" or "dungeon")
				r.right:SetTextColor(BP.Color(g.kind == "raid" and "danger" or "npc"))
				place(r)
			end
			local seenElite = {}
			for _, el in ipairs(data.elites) do
				local k = el.id .. tostring(el.title)
				if not seenElite[k] then
					seenElite[k] = true
					local r = guideRow(page)
					rowGlyph(r, "icon-kill", "warning")
					r.name:SetText(tostring(el.title or "?"))
					r.sub:SetText("for " .. itemName(el.id))
					r.right:SetText("elite"); r.right:SetTextColor(BP.Color("warning"))
					place(r)
				end
			end
		end

		head("star", "Items", #data.items .. (#data.items == 1 and " pick" or " picks"))
		local KIND = { quests = "Quest", dungeons = "Dungeon", raids = "Raid", farming = "Farm", crafting = "Craft", vendors = "Vendor", pvp = "PvP", faire = "Faire", auction = "Auction House" }
		for _, it in ipairs(data.items) do
			local bits = { it.slot }
			if KIND[it.kind] then bits[#bits + 1] = KIND[it.kind] end
			if it.quests > 0 then bits[#bits + 1] = it.quests .. (it.quests == 1 and " quest" or " quests") end
			if it.steps > 0 then bits[#bits + 1] = it.steps .. (it.steps == 1 and " step" or " steps") end
			if it.learn then bits[#bits + 1] = "learn " .. it.learn end
			local r = guideRow(page)
			rowItem(r, it.id, false)
			r.name:SetText(itemName(it.id)); r.name:SetTextColor(itemColor(it.id))
			r.sub:SetText(table.concat(bits, "  ·  ") .. (it.failed and ("  ·  " .. BP.InlineIcon("info", 11, "textMuted") .. " no Polestar guide: " .. BP.GuideWhy(it.failed)) or ""))
			r.right:SetText(BP.EffortText(it.seconds)); r.right:SetTextColor(BP.Color("textDim"))
			r.tip = function(tt) tt:SetItemByID(it.id) end
			place(r)
		end
	end

	child:SetHeight(-y + 20)
	page.scroll:UpdateThumb()
end

---------------------------------------------------------------------------
-- Details flyout: one pick in full, with directions (Polestar) and the way
-- to Forever Leveling BiS and Polestar's own item page
---------------------------------------------------------------------------

local OWNER = "BiSPath"
local flyout

local function zoneName(map)
	local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	return info and info.name or nil
end

-- Polestar's arrow to a quest's giver (or, in your log, its ender): the
-- Sets view's chain steps. -> true when it points.
function BP.PointAtQuest(id, state, title)
	local stop = stopFor(id, state == "log" and "log" or nil)
	local Nav = Polestar and Polestar.Nav and Polestar.Nav.API
	if stop and stop.map and Nav and Nav.Navigate and Nav.Navigate(OWNER, stop.map, stop.x, stop.y, stop.name or title) then
		BP.Print("Polestar's arrow: " .. tostring(stop.name or title or "?") .. (zoneName(stop.map) and (", " .. zoneName(stop.map)) or ""))
		return true
	end
	BP.Print("No place to point to for " .. tostring(title or "this step") .. ".")
	return false
end


local function codex() return Polestar and Polestar.Codex end

local function npcName(id)
	local C = codex()
	local n = id and C and C.Npc(id)
	return n and n.name or (id and ("NPC " .. id)) or "?"
end

-- Who drops an item a quest asks for, and where: "  from Nekrum Gutchewer,
-- Zul'Farrak" (the likeliest dropper), or "" when nothing drops it.
local function dropText(itemId)
	local C, L = codex(), Polestar and Polestar.Lookup
	local rec = itemId and C and C.Item and C.Item(itemId)
	local npc, best = nil, -1
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "drop" and s.npc and (s.chance or 0) > best then npc, best = s.npc, s.chance or 0 end
	end
	if not npc then return "" end
	local zone
	if L and L.QuestEnd then
		local ok, at = pcall(L.QuestEnd, { npc = { npc } }, nil, nil, true)
		zone = ok and at and at.spawn and zoneName(at.spawn.map) or nil
	end
	return colored("textMuted", "  from " .. npcName(npc) .. (zone and (", " .. zone) or ""))
end
BP.DropText = dropText

-- The next place to go for this source: the giver of the chain's next quest,
-- else the source's own place (Polestar's row: giver, vendor, mob, entrance).
local function nextPlace(e)
	local row = e.src and e.src.row or {}
	if row.type == "quest" then
		local from
		if Polestar and Polestar.PlayerPoint then
			local ok, p = pcall(Polestar.PlayerPoint)
			if ok then from = p end
		end
		local stop = questStop(row, from)
		if stop and stop.map and stop.x and stop.y and stop.name and not stop.inBags then
			local what = stop.startItem and ("drops " .. stop.startItem) or (stop.handIn and "hand in " or "") .. (stop.title or row.label or "quest")
			return stop.map, stop.x, stop.y, stop.name .. " (" .. what .. ")"
		end
	end
	if row.map and row.x and row.y then return row.map, row.x, row.y, row.label end
end

-- The next place in words, for the row's Show the way button: nil when
-- there's nowhere to point.
function BP.NextPlaceText(e)
	local map, _, _, title = nextPlace(e)
	if not map then return nil end
	return tostring(title or "?") .. (zoneName(map) and (", " .. zoneName(map)) or "")
end

-- Point Polestar's arrow at a pick's next place (the row's Show the way
-- button or Alt-click, and the details' Take me there).
function BP.GoTo(e)
	local map, x, y, title
	if e then map, x, y, title = nextPlace(e) end
	local Nav = Polestar and Polestar.Nav and Polestar.Nav.API
	if map and Nav and Nav.Navigate and Nav.Navigate(OWNER, map, x, y, title or itemName(e.pick.id)) then
		BP.Print("Polestar's arrow: " .. tostring(title or "?") .. (zoneName(map) and (", " .. zoneName(map)) or ""))
		return true
	end
	BP.Print("No place to point to for this one: click the row for its details.")
	return false
end

local STATE = {
	done = { "check", "success", "done" },
	log = { "icon-accept", "npc", "in your log" },
	open = { "icon-accept", "accent", "ready to take" },
	later = { "hourglass", "textMuted", "later" },
}

-- A chain as lines, one per quest, for the details and the tracker: the
-- header ("Quest chain · 3 of 7 done · 4 to go" and a mark per quest), then
-- each quest numbered, the next one marked, the reward's item on the last,
-- and under each quest still to do where it happens and why it waits.
-- placesFor: "all" (the details) or "next" (the tracker, which is narrow).
-- -> { { head = true, text } | { text, indent, small } }
function BP.ChainLines(chain, itemId, placesFor)
	local out = {}
	if not chain then return out end
	out[#out + 1] = { head = true, text = string.upper("Quest chain") .. "  ·  " .. (chain.done > 0
		and string.format("%d OF %d DONE  ·  %d TO GO", chain.done, chain.total, chain.toGo)
		or string.format("%d QUESTS", chain.total)) }
	out[#out + 1] = { text = chainPips(chain), indent = 4 }
	for i, q in ipairs(chain.steps) do
		local st = STATE[q.state] or STATE.later
		local done = q.state == "done" or q.skipped
		local name = colored(done and "textMuted" or (q.next and "accent" or "text"), i .. ". " .. q.title .. (q.skipped and " (skipped)" or ""))
		local tail = ""
		if q.next then tail = colored("accent", "  next") end
		if q.reward and itemId then tail = tail .. colored("textMuted", "  ·  reward: ") .. colored("item", itemName(itemId)) end
		out[#out + 1] = { text = BP.InlineIcon(done and "check" or st[1], 11, done and "success" or st[2]) .. " " .. name .. tail, indent = 4 }
		if not done and (placesFor == "all" or q.next) then
			local sub = {}
			if q.state == "log" then sub[#sub + 1] = colored("npc", "in your log") end
			if q.stop then sub[#sub + 1] = stopText(q.stop) end
			if q.state == "later" and q.why then sub[#sub + 1] = colored("warning", tostring(q.why)) end
			if #sub > 0 then out[#out + 1] = { text = colored("textMuted", table.concat(sub, colored("textMuted", "  ·  "))), indent = 20, small = true } end
		end
	end
	return out
end

-- What a pick needs, as short lines for the tracker's details: the quest
-- chain with your progress, what this step asks (live counts from your log),
-- things to bring, gold, reputation, the drop's odds, the time. Each line:
-- { head = true, text } or { text, indent }.
function BP.DetailLines(e)
	local out = {}
	local function head(s) out[#out + 1] = { head = true, text = string.upper(s) } end
	local function line(s, indent) out[#out + 1] = { text = s, indent = indent or 0 } end
	if not (e and e.src) then return out end
	local row = e.src.row or {}
	local C, L = codex(), Polestar and Polestar.Lookup
	local K2 = Polestar and Polestar.Compat
	if row.type == "quest" and row.src and row.src.quest then
		local qid = row.src.quest
		local ok, prog = false, nil
		if L and L.ChainProgress then ok, prog = pcall(L.ChainProgress, qid) end
		local stage = qid
		if ok and prog and prog.quests and #prog.quests > 1 then
			for _, l in ipairs(BP.ChainLines(chainSteps(qid, "next"), e.pick and e.pick.id, "next")) do
				if l.head then out[#out + 1] = l else line(l.text, l.indent) end
			end
			local cur = prog.quests[prog.step]
			if cur then stage = cur.id end
		end
		-- This step: live from your log when you hold the quest, else what it asks.
		local q = C and C.Quest(stage)
		local live = K2 and K2.IsOnQuest and K2.IsOnQuest(stage) and K2.GetQuestObjectives and K2.GetQuestObjectives(stage)
		if type(live) == "table" and #live > 0 then
			head("Now: " .. (q and q.title or "this quest"))
			for _, o in ipairs(live) do
				local done = o.finished
				local label = (o.text ~= "" and o.text) or "Objective"
				line(BP.InlineIcon(done and "check" or "circle", 10, done and "success" or "textMuted") .. " "
					.. colored(done and "textMuted" or "text", label) .. colored("textMuted", string.format("  %d/%d", o.numFulfilled or 0, o.numRequired or 1)), 4)
			end
		elseif q and q.objectives and #q.objectives > 0 then
			head("Now: " .. (q.title or "this quest"))
			for _, o in ipairs(q.objectives) do
				local what, from
				if o.type == "kill" then what = "Kill " .. npcName(o.id)
				elseif o.type == "item" then what, from = "Collect " .. itemName(o.id), dropText(o.id)
				elseif o.type == "object" then
					local ob = C.Object and C.Object(o.id)
					what = "Use " .. (ob and ob.name or "an object")
				else what = o.text or "Event" end
				line("- " .. what .. ((o.count or 1) > 1 and colored("textMuted", "  x" .. o.count) or "") .. (from or ""), 4)
			end
		elseif q then
			head("Now: " .. (q.title or "this quest"))
		end
		local starts = q and q.start and q.start.npc and q.start.npc[1]
		local ends = q and q["end"] and q["end"].npc and q["end"].npc[1]
		if starts or ends then
			line(colored("textMuted", (starts and ("Given by " .. npcName(starts)) or "") .. ((ends and ends ~= starts) and ((starts and "  ·  hand in to " or "Hand in to ") .. npcName(ends)) or "")), 4)
		end
	elseif row.type == "drop" then
		head("Drop")
		local chance = row.chance or (row.src and row.src.chance)
		line("From " .. colored("text", npcName(row.src and row.src.npc)) .. (chance and string.format("  ·  %.1f%%", chance) or ""), 4)
		if chance and chance > 0 then line(string.format("About %d %s on average", math.ceil(100 / chance), row.instance and "runs" or "kills"), 4) end
	elseif row.type == "vendor" or row.type == "rep" then
		head("Vendor")
		line(colored("text", tostring(row.label or "?")) .. (row.zone and colored("textMuted", "  ·  " .. row.zone) or ""), 4)
		if row.whyText then line(colored("warning", row.whyText), 4) end
	elseif row.type == "craft" then
		head("Craft: what to bring")
		local reag = BP.Reagents and BP.Reagents(e.pick.id, row.src and row.src.spell)
		for _, r in ipairs(reag or {}) do
			local have = BP.Have and BP.Have(r.item) or 0
			local enough = have >= (r.count or 1)
			line(BP.InlineIcon(enough and "check" or "circle", 10, enough and "success" or "textMuted") .. " " .. itemName(r.item)
				.. colored("textMuted", string.format("  %d/%d", math.min(have, r.count or 1), r.count or 1)), 4)
		end
	end
	if (e.src.gold or 0) > 0 then
		head("Gold")
		line(BP.Money(e.src.gold) .. (e.src.goldNote and colored("textMuted", "  ·  " .. e.src.goldNote) or ""), 4)
	end
	if e.src.repNeeds and #e.src.repNeeds > 0 then
		head("Reputation first")
		for _, need in ipairs(e.src.repNeeds) do
			local want = BP.STANDING and BP.STANDING[need.standing] or tostring(need.standing)
			local now = BP.Standing and BP.Standing(need.faction)
			local have = BP.STANDING and BP.STANDING[now or need.have] or "?"
			local rate = (BP.RepGates and need.faction) and ("  ·  about " .. BP.EffortText(need.seconds):gsub("^~", "") .. " (estimated), " .. BP.RepGates.RateText(need.faction, need.have)) or ""
			line(colored("text", want .. " with " .. need.name) .. colored("textMuted", "  (you: " .. have .. ")" .. rate), 4)
		end
	end
	local parts = BP.TimeParts and BP.TimeParts(e) or {}
	if #parts > 0 then
		head("Time")
		for _, p in ipairs(parts) do line(colored("textMuted", p), 4) end
	end
	return out
end

local function buildFlyout()
	flyout = CreateFrame("Frame", "BiSPathDetails", frame)
	flyout:SetWidth(BP.Account().detailsWidth or 340)
	flyout:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, 0)
	flyout:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 6, 0) -- as tall as the window
	BP.MakeResizable(flyout, 300, 200, 700, 1400, function(w) BP.Account().detailsWidth = math.floor(w + 0.5) end)
	flyout:SetScript("OnSizeChanged", function(self) if self:IsShown() and self.entry then showDetails(self.entry) end end)
	flyout:EnableMouse(true)
	local bg = tex(flyout, "BACKGROUND", "bg")
	bg:SetAllPoints()
	BP.Border(flyout, 1, 1, 1, 0.12)
	local head = CreateFrame("Frame", nil, flyout)
	head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(64)
	local band = tex(head, "BACKGROUND", "sidebar")
	band:SetAllPoints()
	flyout.icon = head:CreateTexture(nil, "ARTWORK")
	flyout.icon:SetSize(36, 36)
	flyout.icon:SetPoint("LEFT", 14, 0)
	flyout.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	flyout.title = text(head, "title", "text")
	flyout.title:SetPoint("TOPLEFT", flyout.icon, "TOPRIGHT", 10, -1)
	flyout.title:SetPoint("RIGHT", -36, 0)
	flyout.sub = text(head, "small", "textMuted")
	flyout.sub:SetPoint("BOTTOMLEFT", flyout.icon, "BOTTOMRIGHT", 10, 1)
	flyout.sub:SetPoint("RIGHT", -36, 0)
	local close = CreateFrame("Button", nil, head)
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -8, -8)
	close.x = close:CreateTexture(nil, "ARTWORK")
	close.x:SetSize(12, 12)
	close.x:SetPoint("CENTER")
	close.x:SetTexture(MEDIA .. "close")
	close.x:SetVertexColor(BP.Color("textMuted"))
	close:SetScript("OnClick", function() flyout:Hide() end)
	local hair = tex(head, "ARTWORK", "text", 0.08)
	hair:SetPoint("BOTTOMLEFT"); hair:SetPoint("BOTTOMRIGHT"); hair:SetHeight(1)

	-- Actions.
	local bar = CreateFrame("Frame", nil, flyout)
	bar:SetPoint("TOPLEFT", 12, -74); bar:SetPoint("TOPRIGHT", -12, -74); bar:SetHeight(88)
	flyout.go = primary(bar, "Take me there", function() BP.GoTo(flyout.entry) end, 150)
	flyout.go:SetHeight(26)
	flyout.go:SetPoint("TOPLEFT")
	flyout.guide = pill(bar, "Guide for this item", function()
		local e = flyout.entry
		local L = Polestar and Polestar.Lookup
		if not (e and L and L.Guide) then return end
		local gid, why = L.Guide("item", e.pick.id, e.src and e.src.row)
		if not gid then BP.Print("No Polestar guide for it: " .. BP.GuideWhy(why) .. ".") end
	end)
	flyout.guide:SetPoint("LEFT", flyout.go, "RIGHT", 6, 0)
	flyout.lookup = pill(bar, "Polestar Lookup", function()
		local e = flyout.entry
		local L = Polestar and Polestar.Lookup
		if e and L and L.Show then L.Show(itemName(e.pick.id), "item", e.pick.id) end
	end)
	flyout.lookup:SetPoint("TOPLEFT", flyout.go, "BOTTOMLEFT", 0, -6)
	flyout.flb = pill(bar, "Open Forever Leveling BiS", function()
		local open = SlashCmdList and SlashCmdList.FOREVERLEVELINGBIS
		if open then open("") end
	end)
	flyout.flb:SetPoint("LEFT", flyout.lookup, "RIGHT", 6, 0)
	flyout.chat = pill(bar, "Link in chat", function()
		local e = flyout.entry
		if e and e.pick then BP.LinkInChat(e.pick.id) end
	end)
	flyout.chat:SetPoint("TOPLEFT", flyout.lookup, "BOTTOMLEFT", 0, -6)
	flyout.chat.tooltip = function(tt)
		tt:AddLine("Link in chat")
		tt:AddLine("This item in the chat box you are typing in, or a new one.", 0.7, 0.7, 0.7, true)
	end
	flyout.flb.tooltip = function(tt)
		tt:AddLine("Open Forever Leveling BiS")
		tt:AddLine("Its API cannot open the window on one item yet: find it under its slot.", 0.7, 0.7, 0.7, true)
	end

	flyout.scroll = scrollArea(flyout)
	flyout.scroll:SetPoint("TOPLEFT", 16, -170)
	flyout.scroll:SetPoint("BOTTOMRIGHT", -12, 12)
	flyout.regions = {}
end


function showDetails(e)
	if not (e and e.pick) then return end
	if not flyout then buildFlyout() end
	flyout.entry = e
	local id = e.pick.id
	flyout.icon:SetTexture(itemIcon(id))
	flyout.title:SetText(itemName(id))
	flyout.title:SetTextColor(itemColor(id))
	local pct = math.floor((e.pct or 1) * 100 + 0.5)
	local bits = { e.slot.label, pct .. "% of best" }
	if e.src then bits[#bits + 1] = BP.EffortText(BP.PickSeconds(e)) end
	if e.value and e.value > 0 and not e.have then bits[#bits + 1] = BP.GainText(e) end
	flyout.sub:SetText(table.concat(bits, "  ·  "))

	local child = flyout.scroll.child
	for _, r in ipairs(flyout.regions) do r:Hide() end
	flyout.regions = {}
	local width = flyout.scroll:GetWidth() - 10
	local y = 0
	local function add(role, color, s, indent, gap)
		local fs = child:CreateFontString(nil, "OVERLAY")
		BP.Font(fs, role)
		fs:SetTextColor(BP.Color(color))
		fs:SetJustifyH("LEFT")
		fs:SetWordWrap(true)
		fs:SetWidth(width - (indent or 0))
		fs:SetPoint("TOPLEFT", indent or 0, y - (gap or 0))
		fs:SetText(s)
		y = y - (gap or 0) - fs:GetStringHeight() - 4
		flyout.regions[#flyout.regions + 1] = fs
	end
	local function head(s) add("caption", "textMuted", string.upper(s), 0, 12) end

	local row = e.src and e.src.row or {}
	local C, L = codex(), Polestar and Polestar.Lookup
	head("Where it comes from")
	add("note", "textDim", sourceText(e.src), 0, 2)
	local mapId, _, _, placeTitle = nextPlace(e)
	if mapId and row.type ~= "quest" then add("note", "textDim", BP.InlineIcon("icon-goto", 12, "place") .. " Next stop: " .. colored("text", tostring(placeTitle or "?")) .. (zoneName(mapId) and colored("textMuted", ", " .. zoneName(mapId)) or ""), 0, 2) end

	if row.type == "quest" and row.src and row.src.quest then
		local qid = row.src.quest
		local ok, prog = false, nil
		if L and L.ChainProgress then ok, prog = pcall(L.ChainProgress, qid) end
		local chain = ok and prog and prog.quests and chainSteps(qid, true)
		if chain then
			for _, l in ipairs(BP.ChainLines(chain, e.pick and e.pick.id, "all")) do
				if l.head then add("caption", "textMuted", l.text, 0, 12)
				else add(l.small and "small" or "note", "textDim", l.text, l.indent, 1) end
			end
		else
			head("Quest")
			local q = C and C.Quest(qid)
			add("note", "text", q and q.title or ("Quest " .. qid), 4, 1)
		end
		local q = C and C.Quest(qid)
		if q and q.objectives and #q.objectives > 0 then
			head("What the reward quest asks")
			for _, o in ipairs(q.objectives) do
				local what, from
				if o.type == "kill" then what = "Kill " .. npcName(o.id)
				elseif o.type == "item" then what, from = "Collect " .. itemName(o.id), dropText(o.id)
				elseif o.type == "object" then
					local ob = C.Object and C.Object(o.id)
					what = "Use " .. (ob and ob.name or "an object")
				else what = o.text or "Event" end
				add("note", "textDim", "- " .. what .. ((o.count or 1) > 1 and colored("textMuted", "  x" .. o.count) or "") .. (from or ""), 8, 1)
			end
		end
		local qs = q and q.start
		if qs and qs.npc and qs.npc[1] then
			add("small", "textMuted", "Given by " .. npcName(qs.npc[1]) .. ((q["end"] and q["end"].npc and q["end"].npc[1] and q["end"].npc[1] ~= qs.npc[1]) and ("  ·  handed in to " .. npcName(q["end"].npc[1])) or ""), 0, 6)
		end
	elseif row.type == "drop" then
		head("Drop")
		local chance = row.chance or (row.src and row.src.chance)
		add("note", "textDim", "From " .. colored("text", npcName(row.src and row.src.npc)) .. (chance and string.format("  ·  %.1f%% chance", chance) or ""), 4, 1)
		if chance and chance > 0 then
			local runs = 100 / chance
			add("note", "textDim", string.format("About %d %s on average", math.ceil(runs), row.instance and "runs" or "kills"), 4, 1)
		end
	elseif row.type == "vendor" or row.type == "rep" then
		head("Vendor")
		add("note", "textDim", colored("text", tostring(row.label or "?")) .. (row.zone and colored("textMuted", "  ·  " .. row.zone) or ""), 4, 1)
		-- What the vendor really charges: read from its window, else a Faire
		-- ticket prize (Gelvas Grimegate), else a currency vendor's note; the
		-- data's gold price only for a plain gold vendor.
		local npc = row.src and row.src.npc
		local read = npc and BP.MerchantPrice and BP.MerchantPrice(npc, id)
		local tickets = npc and BP.TicketVendor and BP.TicketVendor(npc)
		if read then
			if read.gold and read.gold > 0 then add("note", "textDim", "Costs " .. BP.Money(read.gold) .. (read.cur and "  ·  and:" or ""), 4, 1) end
			if read.cur then
				local _, _, note = BP.RecordedCost(read, id)
				if note then add("note", "textDim", note, 4, 1) end
			end
		elseif tickets then
			local n = BP.FAIRE_TICKETS and BP.FAIRE_TICKETS[id]
			add("note", "textDim", "Costs " .. (n and (n .. " Darkmoon Faire tickets") or "Darkmoon Faire tickets"), 4, 1)
			if e.src and e.src.goldNote then add("note", "textMuted", e.src.goldNote, 4, 1) end
		elseif e.src and e.src.goldNote and e.src.goldNote:find("^Costs ") then
			add("note", "textDim", e.src.goldNote, 4, 1)
		else
			local cost = row.price or (row.src and row.src.cost)
			if cost and cost > 0 then add("note", "textDim", "Costs " .. (BP.Money(cost)), 4, 1) end
		end
		if row.whyText then add("note", "warning", row.whyText, 4, 1) end
	elseif row.type == "craft" then
		head("Craft")
		add("note", "textDim", tostring(row.label or "Crafted") .. (row.whyText and colored("warning", "  ·  " .. row.whyText) or ""), 4, 1)
		local reag = BP.Reagents and BP.Reagents(id, row.src and row.src.spell)
		for _, r in ipairs(reag or {}) do
			add("note", "textDim", "- " .. itemName(r.item) .. colored("textMuted", "  x" .. (r.count or 1)), 8, 1)
		end
	end
	if e.src and e.src.repNeeds and #e.src.repNeeds > 0 then
		head("Reputation first")
		for _, need in ipairs(e.src.repNeeds) do
			local want = BP.STANDING and BP.STANDING[need.standing] or tostring(need.standing)
			local have = BP.STANDING and BP.STANDING[need.have] or "?"
			add("note", "textDim", colored("warning", (need.questTitle or "A quest in the chain")) .. " wants " .. colored("text", want .. " with " .. need.name)
				.. colored("textMuted", "  (you: " .. have .. ", " .. BP.EffortText(need.seconds) .. " estimated)"), 4, 1)
			local gid, title = BP.RepGuide(need.faction, need.name)
			if gid then
				flyout.repButtons = flyout.repButtons or {}
				local b = flyout.repButtons[need.faction]
				if not b then
					b = pill(child, "Open Polestar's guide", nil)
					flyout.repButtons[need.faction] = b
				end
				b.label:SetText("Open \"" .. title .. "\"")
				b:SetWidth(b.label:GetStringWidth() + 18)
				b:SetScript("OnClick", function() BP.OpenPolestarGuide(gid) end)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", 8, y - 2)
				b:Show()
				flyout.regions[#flyout.regions + 1] = b
				y = y - 30
			end
		end
	end
	if e.bundle then
		head("Bundled")
		local names = {}
		for _, m in ipairs(e.bundle.members) do if m ~= e then names[#names + 1] = itemName(m.pick.id) end end
		add("note", "textDim", "Shares runs in " .. tostring(e.bundle.name) .. " with " .. table.concat(names, ", "), 4, 1)
	end
	if e.alts and #e.alts > 0 then
		head("Other choices for " .. e.slot.label)
		for _, alt in ipairs(e.alts) do
			local p2 = e.ref > 0 and math.floor(alt.score / e.ref * 100 + 0.5) or 100
			add("note", "textDim", icon(alt.id) .. " " .. itemName(alt.id) .. colored("textMuted", string.format("  %d%%  ·  %s  (right-click the row to switch)", p2, BP.EffortText(alt.src and alt.src.seconds))), 4, 1)
		end
	end
	child:SetHeight(-y + 10)
	flyout.scroll:UpdateThumb()
	flyout:Show()
end
BP.ShowDetails = function(e) if frame then showDetails(e) end end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- The tab row, left to right: Plan, its chevron, the rest; Settings right.
local function layoutTabs()
	local x = PAD
	for _, key in ipairs({ "plan", "guide", "quests", "dungeons", "raids", "sets", "bis" }) do
		local t = tabs[key]
		if t then
			t:SetWidth(t.label:GetStringWidth() + 20)
			t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", x, 0)
			x = x + t:GetWidth() + 4
			if key == "plan" and frame.flow then
				frame.flow:ClearAllPoints(); frame.flow:SetPoint("BOTTOMLEFT", x + 2, 7)
				x = x + 22
			end
		end
	end
	if tabs.settings then
		tabs.settings:SetWidth(tabs.settings.label:GetStringWidth() + 20)
		tabs.settings:ClearAllPoints(); tabs.settings:SetPoint("BOTTOMRIGHT", -PAD, 0)
	end
end

-- What each tab holds for your plan, as a count after its name: picks to
-- get, quests with an upgrade, dungeons the picks take you to.
function BP.TabCounts(p)
	local out = {}
	if not p then return out end
	local picks, insts, seen = 0, 0, {}
	for _, e in ipairs(p.slots or {}) do
		if e.pick and not e.have and not e.small then
			picks = picks + 1
			local src = e.src
			local name = src and (src.kind == "dungeons" or src.kind == "raids") and src.bundle and src.bundle.name
			if name and not seen[name] then seen[name] = true; insts = insts + 1 end
		end
	end
	out.guide = picks > 0 and picks or nil
	out.quests = p.quests and #p.quests > 0 and #p.quests or nil
	out.dungeons = insts > 0 and insts or nil
	return out
end

local function tabCounts()
	if not frame then return end
	local n = BP.TabCounts(plan)
	for key, t in pairs(tabs) do
		t.label:SetText(t.name .. (n[key] and ("  " .. colored("textDim", tostring(n[key]))) or ""))
	end
	layoutTabs()
end

local JOURNAL_VIEW = { dungeons = "plan", raids = "raids", sets = "sets" }
local function selectTab(key)
	if not pages[key] then key = "plan" end
	-- Kept: the window opens on it again, after a /reload too; and step ②'s
	-- tab, for its button in the header.
	BP.Settings().lastTab = key
	if key ~= "plan" then BP.Settings().lastGear = key end

	for k, t in pairs(tabs) do
		local on = k == key
		t.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
		t.line:SetShown(on)
	end
	-- (Dungeons, Raids and Sets share one page, the journal, each its view.)
	for k, pg in pairs(pages) do if k ~= key then pg:Hide() end end
	pages[key]:Show()
	if key == "guide" then renderGuide(pages.guide) end
	if key == "settings" and pages.settings.sync then pages.settings.sync() end
	local view = JOURNAL_VIEW[key]
	if view and BP.Journal then
		local st = BP.Journal.state
		if st.kind ~= view then st.kind, st.query, st.open = view, nil, nil end
		BP.Journal.Render()
	end
	if key == "bis" and BP.BisView then BP.BisView.Render() end
	if key == "quests" and BP.QuestsView then BP.QuestsView.Render() end
end

-- The header's path meter.
function BP.SpecLabel(spec)
	spec = tostring(spec or "?")
	return (BP.SPEC_NAMES and BP.SPEC_NAMES[spec:lower()]) or (spec:gsub("^%l", string.upper))
end

-- The chip's menu: plan for FLBiS's spec, score yours exactly (FLBiS's spec
-- lines), or Optimize for the spec now chosen.
function BP.SpecSyncMenu()
	local st = BP.SpecSync()
	if not st then return end
	local s = BP.Settings()
	local items = { { text = "Plan: " .. BP.SpecLabel(st.want) .. "   ·   FLBiS: " .. BP.SpecLabel(st.flb), header = true } }
	if st.stale then
		items[#items + 1] = { text = "Optimize for " .. BP.SpecLabel(st.want) .. " now", color = "accent", func = function() BP.RunOptimize() end }
	end
	if not st.follows then
		items[#items + 1] = { text = "Plan for " .. BP.SpecLabel(st.flb) .. " (follow FLBiS from now on)", func = function()
			s.specMode = "main"
			if BP.SyncControls then BP.SyncControls() end
			BP.Print("Planning for FLBiS's spec, " .. BP.SpecLabel(st.flb) .. ": change it in FLBiS and the plan follows.")
			BP.RunOptimize()
		end }
	end
	if not st.exact then
		items[#items + 1] = { text = "Score " .. BP.SpecLabel(st.want) .. " exactly: add it to FLBiS's spec lines", func = function()
			BP.Print("In Forever Leveling BiS: Settings, Spec lines, add " .. BP.SpecLabel(st.want)
				.. " as an off spec. FLBiS then scores it exactly, and BiS Path uses that score (your pin stays).")
			if BP.BisView and BP.BisView.OpenFLBiS then pcall(BP.BisView.OpenFLBiS) end
		end }
	end
	items[#items + 1] = { text = "Keep as it is" }
	BP.ShowMenu(nil, items)
end

local function refreshSync()
	local c = frame and frame.sync
	if not c then return end
	local st = BP.SpecSync()
	local show = st and (st.stale or not st.exact)
	c:SetShown(show or false)
	if not show then return end
	local t
	if st.stale then t = "Plan is " .. BP.SpecLabel(BP.LastPlan.spec) .. "  ·  now " .. BP.SpecLabel(st.want) .. ": Optimize"
	else t = BP.SpecLabel(st.want) .. "  ·  FLBiS on " .. BP.SpecLabel(st.flb) end
	c.label:SetText(t)
	c:SetWidth(c.label:GetStringWidth() + 16)
end
BP.RefreshSpecSync = refreshSync

-- FLBiS's spec changed: the chip says so; a plan that follows FLBiS
-- optimizes again for its new spec (once, a moment later).
local followPending = false
BP.On("LOGIN", function()
	local FLB = BP.FLB()
	if not (FLB and FLB.OnChanged) then return end
	FLB.OnChanged(function()
		refreshSync()
		local st = BP.SpecSync()
		if not (st and st.follows and st.stale) or followPending or not (C_Timer and C_Timer.After) then return end
		followPending = true
		C_Timer.After(2, function()
			followPending = false
			local now = BP.SpecSync()
			if now and now.follows and now.stale and not (BP.IsOptimizing and BP.IsOptimizing()) then
				BP.Note("Forever Leveling BiS is on " .. BP.SpecLabel(now.flb) .. " now: planning for it.")
				BP.RunOptimize()
			end
		end)
	end)
end)

function BP.RefreshHeader()
	refreshSync()
	local m = frame and frame.meter
	if not m then return end
	local J = BP.Journey
	local done, total = 0, 0
	if J and plan then done, total = J.PathDone(plan) end
	m:SetShown(total > 0)
	if total == 0 then return end
	local all = done >= total
	m.label:SetText((all and colored("success", "Path done") or ("Path  " .. colored("text", done .. "/" .. total))))
	m.bar:Set(done / total, all and "success" or "accent")
end

local function subtitle()
	local FLB = BP.FLB()
	local spec = FLB and FLB.GetSpec() or nil
	local _, classFile = UnitClass("player")
	local className = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]) or classFile or ""
	local specName = spec and (spec:gsub("^%l", string.upper)) or ""
	local level, target = UnitLevel("player") or 0, BP.TargetLevel()
	if plan and plan.lines and plan.lines[1] then
		local names = {}
		for _, l in ipairs(plan.lines) do names[#names + 1] = l.label end
		specName = table.concat(names, " + ")
		if #plan.lines > 1 then specName = specName .. " (hybrid)" end
	end
	local base = string.format("%s %s  ·  level %d", specName, className, level)
	if target ~= level then base = base .. "  ·  |c" .. BP.Hex("accent") .. "planning for " .. target .. "|r" end
	if BP.Settings().content.pvp then
		local rank, name = BP.PvPRank()
		base = base .. "  ·  PvP " .. (rank > 0 and ((name or "rank") .. " " .. rank) or "unranked")
	end
	-- The plan at a glance: what's left to get, and the time it takes.
	if plan then
		local n = BP.TabCounts(plan).guide
		if n then
			base = base .. "  ·  |c" .. BP.Hex("text") .. n .. (n == 1 and " pick" or " picks") .. " to get|r"
				.. ((plan.seconds or 0) > 0 and ("  " .. BP.EffortText(plan.seconds)) or "")
		elseif plan.slots and #plan.slots > 0 then
			base = base .. "  ·  |c" .. BP.Hex("success") .. "every pick in hand|r"
		end
	end
	return base
end

-- More options as short words: "any time · any gold · wishes".
local function optionBits(s)
	local bits = {}
	bits[#bits + 1] = s.session and (s.session .. " h") or "any time"
	bits[#bits + 1] = (s.goldBudget == 0 and "no gold") or (s.goldBudget and (s.goldBudget .. "g")) or "any gold"
	if s.useWishLists then bits[#bits + 1] = "wishes" end
	if s.preferIlvl then bits[#bits + 1] = "higher ilvl" end
	if s.weaponSetup then bits[#bits + 1] = BP.SETUP_LABEL[s.weaponSetup] or s.weaponSetup end
	if (s.minUpgrade or 0) > 0 then bits[#bits + 1] = "+" .. s.minUpgrade .. "% or more" end
	if s.order == "fastest" then bits[#bits + 1] = "fastest first" elseif s.order == "impact" then bits[#bits + 1] = "biggest first" end
	return bits
end

-- The folded settings: what the plan on screen was made with ("Level 60 ·
-- Holy · High effort"), then where time goes and the options, and a note
-- when the settings have changed since.
function BP.SettingsSummary(p)
	local s = BP.Settings()
	local spec
	if p.specMode == "sets" then spec = "Two sets"
	elseif p.lines and p.lines[1] then
		local names = {}
		for _, l in ipairs(p.lines) do names[#names + 1] = l.label end
		spec = table.concat(names, " + ") .. (#p.lines > 1 and " (hybrid)" or "")
	end
	local title = "Level " .. tostring(p.target or BP.TargetLevel())
		.. (spec and ("  ·  " .. spec) or "") .. "  ·  " .. (BP.PlanEffortText and BP.PlanEffortText(p) or BP.EFFORT_LABEL[p.effort or s.effort] or "")
	local where = {}
	for _, c in ipairs(BP.CONTENT) do if s.content[c.key] and c.key ~= "grinds" then where[#where + 1] = c.label end end
	local line = (#where > 0 and table.concat(where, ", ") or "nothing chosen") .. "  ·  " .. table.concat(optionBits(s), " · ")
	local changed = (p.target and p.target ~= BP.TargetLevel()) or (p.effort and p.effort ~= s.effort)
		or (p.weaponPref ~= nil and p.weaponPref ~= (s.weaponSetup or false))
		or (p.specMode and BP.EffectiveSpecMode and p.specMode ~= BP.EffectiveSpecMode()
			-- a pinned spec whose line moved with a talent swap is the same plan
			and not (p.specPin and p.specPin == (BP.PinnedSpec and BP.PinnedSpec())))
	if changed then title = title .. "   " .. colored("accent", "settings changed: Optimize to use them") end
	return title, line
end

-- The settings as groups, a caption over a row of pills, laid left to right
-- and wrapped at the card's width: side by side in a wide window, stacked in
-- a narrow one. Then More options and the buttons along the foot. Folded
-- (a plan to show), the card is the two-line summary instead.
local GROUP_GAP, ROW_GAP, CAP_H, PILL_H = 36, 14, 16, 24
function layoutCard()
	local card, body, s = controls.card, controls.body, BP.Settings()
	local folded = not body:IsShown()
	if folded then
		card:SetHeight(56)
		controls.go:ClearAllPoints()
		controls.go:SetPoint("RIGHT", card, "TOPRIGHT", -14, -28)
		return
	end
	local cw = card:GetWidth()
	if not cw or cw < 100 then cw = ((frame and frame:GetWidth()) or W) - 2 * PAD end
	local function row(list, first, gap)
		local out = {}
		for i, w in ipairs(list) do if w:IsShown() then out[#out + 1] = { w, #out == 0 and 0 or (i == 1 and first or gap) } end end
		return out
	end
	local function keyed(t, keys) local out = {} for _, k in ipairs(keys) do out[#out + 1] = t[k] end return out end
	local targets = { controls.minus, controls.level, controls.levelPlus }
	for _, t in ipairs(BP.TARGETS) do targets[#targets + 1] = controls.targets[t.key] end
	local tItems = {}
	for i, w in ipairs(targets) do
		if w:IsShown() then tItems[#tItems + 1] = { w, i == 1 and 0 or i <= 3 and 4 or i == 4 and 12 or 6 } end
	end
	local spec = { controls.specMenu }
	if not (controls.specMenu and controls.specMenu:IsShown()) then
		spec = {}
		for _, b in ipairs(controls.specPills) do spec[#spec + 1] = b end
		spec[#spec + 1] = controls.specHybrid; spec[#spec + 1] = controls.specSets
	end
	local caps = controls.caps
	local groups = {
		{ caps.target, tItems },
		{ caps.spec, row(spec, 0, 6) },
		{ caps.effort, row(keyed(controls.effort, BP.EFFORTS), 0, 6), controls.effortHint },
		{ caps.content, row((function() local o = {} for _, c in ipairs(BP.CONTENT) do o[#o + 1] = controls.content[c.key] end return o end)(), 0, 6) },
	}
	-- Weapons after Spec, when the class has more than one setup to choose.
	if #controls.weaponKeys > 2 then
		table.insert(groups, 3, { caps.weapons, row(keyed(controls.weapons, controls.weaponKeys), 0, 6) })
	end
	if s.showMore then
		groups[#groups + 1] = { caps.session, row(keyed(controls.session, { 0, 1, 2, 4 }), 0, 6) }
		groups[#groups + 1] = { caps.gold, row(keyed(controls.gold, { 0, 100, 300, -1 }), 0, 6) }
		groups[#groups + 1] = { caps.order, row(keyed(controls.order, { "value", "fastest", "impact" }), 0, 6) }
		groups[#groups + 1] = { caps.minUp, row(keyed(controls.minUp, { 0, 5, 10, 20 }), 0, 6) }
		groups[#groups + 1] = { caps.prefs, row({ controls.wish, controls.ilvl }, 0, 6) }
	end
	local LEFT, x, y = 16, 16, 14
	for _, g in ipairs(groups) do
		local cap, items, extra = g[1], g[2], g[3]
		local iw = 0
		for _, it in ipairs(items) do iw = iw + it[2] + it[1]:GetWidth() end
		local capW = cap:GetStringWidth() + (extra and (extra:GetStringWidth() + 8) or 0)
		local gw = math.max(capW, iw)
		if x > LEFT and x + gw > cw - LEFT then x = LEFT; y = y + CAP_H + PILL_H + ROW_GAP + 6 end
		cap:ClearAllPoints()
		cap:SetPoint("TOPLEFT", body, "TOPLEFT", x, -y)
		local ix = x
		for _, it in ipairs(items) do
			ix = ix + it[2]
			it[1]:ClearAllPoints()
			it[1]:SetPoint("LEFT", body, "TOPLEFT", ix, -(y + CAP_H + 6 + PILL_H / 2))
			ix = ix + it[1]:GetWidth()
		end
		x = x + gw + GROUP_GAP
	end
	-- The foot: More options and its summary, the buttons at the right.
	local foot = y + CAP_H + 6 + PILL_H + 22
	controls.more:ClearAllPoints()
	controls.more:SetPoint("LEFT", body, "TOPLEFT", LEFT - 2, -foot)
	controls.go:ClearAllPoints()
	controls.go:SetPoint("RIGHT", card, "TOPRIGHT", -14, -foot)
	card:SetHeight(foot + 26)
end

local function syncControls()
	local s = BP.Settings()
	-- The tracker's zone list follows Upgrade at least and the spec at once.
	if BP.Tracker and BP.Tracker.Refresh then pcall(BP.Tracker.Refresh) end
	controls.level:SetText(tostring(BP.TargetLevel()))
	local tmode = BP.TargetMode()
	for key, b in pairs(controls.targets) do b:SetOn(tmode == key) end
	-- +5 levels is only itself below 55: past it, five levels on is 60, so it
	-- greys out and says so.
	local lvl = UnitLevel("player") or 60
	local n5 = controls.targets.next5
	n5.inactive = (lvl >= 55) and ("At level " .. lvl .. ", five levels on is 60: use Pre-raid 60 or Raid BiS 60 instead.") or nil
	if n5.inactive then n5:SetOn(false); n5.label:SetTextColor(BP.Color("textMuted")) end
	local prevT = controls.levelPlus
	for _, t in ipairs(BP.TARGETS) do
		local b = controls.targets[t.key]
		if b:IsShown() then
			b:ClearAllPoints()
			b:SetPoint("LEFT", prevT, "RIGHT", prevT == controls.levelPlus and 12 or 6, 0)
			prevT = b
		end
	end
	for _, e in ipairs(BP.EFFORTS) do controls.effort[e]:SetOn(s.effort == e) end
	local hours = BP.EFFORT_HOURS[s.effort]
	controls.effortHint:SetText(hours == math.huge and "·  anything, however long" or ("·  up to ~" .. hours .. " h per item"))
	for _, c in ipairs(BP.CONTENT) do controls.content[c.key]:SetOn(s.content[c.key]) end
	controls.wish:SetOn(s.useWishLists)
	for h, b in pairs(controls.session) do b:SetOn((s.session or 0) == h) end
	for h, b in pairs(controls.tonight or {}) do b:SetOn((s.session or 0) == h) end
	for g, b in pairs(controls.gold) do b:SetOn((s.goldBudget == nil and g < 0) or s.goldBudget == g) end
	controls.ilvl:SetOn(s.preferIlvl and true or false)
	for k, b in pairs(controls.weapons) do b:SetOn((s.weaponSetup or "flbis") == k) end
	-- More options: shown or folded, with what is set while folded.
	local open = s.showMore and true or false
	for _, w in ipairs(controls.advanced) do w:SetShown(open) end
	-- With a plan to show, the settings fold to two lines until Edit.
	local folded = plan ~= nil and not s.planOpen
	controls.body:SetShown(not folded)
	controls.fold:SetShown(plan ~= nil)
	controls.fold.label:SetText(folded and "Edit" or "Done")
	controls.moreSummary:ClearAllPoints()
	controls.moreSummary:SetPoint("LEFT", controls.more, "RIGHT", 12, 0)
	controls.moreSummary:SetPoint("RIGHT", plan ~= nil and controls.fold or controls.saved, "LEFT", -12, 0)
	controls.foldTitle:SetShown(folded); controls.foldLine:SetShown(folded)
	if folded then
		local title, line = BP.SettingsSummary(plan)
		controls.foldTitle:SetText(title)
		controls.foldLine:SetText(line)
	end
	for k, b in pairs(controls.order) do b:SetOn((s.order or "value") == k) end
	for k, b in pairs(controls.minUp) do b:SetOn((s.minUpgrade or 0) == k) end
	controls.more.label:SetText(open and "Fewer options" or "More options")
	controls.more:SetWidth(controls.more.label:GetStringWidth() + 6)
	controls.moreSummary:SetText(open and "" or table.concat(optionBits(s), " · "))
	-- The spec pills: your FLBiS spec lines (exact), then your class's other
	-- specs (by FLBiS's weights alone), Hybrid (one set good for every FLBiS
	-- line) and Two sets (a set for your main spec and one for another).
	local specs = BP.AllSpecs()
	if #specs == 0 then specs = { { key = "main", label = "Main" } } end
	local mode = s.specMode or "main"
	local flbLines = 0
	for _, sp in ipairs(specs) do if sp.pinned then flbLines = flbLines + 1 end end
	local prevPill = nil
	for i, sp in ipairs(specs) do
		local b = controls.specPills[i]
		if not b then
			b = pill(controls.specAnchor:GetParent(), sp.label, nil, 60)
			controls.specPills[i] = b
		end
		b.label:SetText(sp.label)
		b:SetWidth(math.max(50, b.label:GetStringWidth() + 18))
		b:SetScript("OnClick", function() s.specMode = sp.key; syncControls() end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine(sp.follows and ("As FLBiS: " .. tostring(sp.spec) .. " (change it in FLBiS and the plan follows)") or (sp.spec or sp.label))
			if sp.follows then
				GameTooltip:AddLine("Plans for the spec your talents are on, and follows when you swap.", 0.7, 0.7, 0.7, true)
			elseif sp.pinned then
				GameTooltip:AddLine("Plans for " .. tostring(sp.spec) .. " whichever talents you're on: quest as one spec, gear for another.", 0.7, 0.7, 0.7, true)
			end
			if not sp.follows and sp.weightsOnly then
				GameTooltip:AddLine("Not set up in Forever Leveling BiS: scored by its " .. tostring(sp.spec) .. " weights alone, and its gains are over what you wear.", 1, 0.82, 0.4, true)
				GameTooltip:AddLine("Add it as a spec line in Forever Leveling BiS's settings for exact scores and its own comparison.", 0.6, 0.6, 0.6, true)
			elseif not sp.follows then
				GameTooltip:AddLine("A spec line in Forever Leveling BiS: exact scores.", 0.7, 0.7, 0.7, true)
				if sp.weights then GameTooltip:AddDoubleLine("Weights", tostring(sp.weights), 0.7, 0.7, 0.7, 1, 1, 1) end
				GameTooltip:AddDoubleLine("Gains compare with", BP.CompareText(sp.compare), 0.7, 0.7, 0.7, 1, 1, 1)
				GameTooltip:AddLine("Spec lines, their weights and what they compare with are set in Forever Leveling BiS.", 0.6, 0.6, 0.6, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		b:ClearAllPoints()
		if prevPill then b:SetPoint("LEFT", prevPill, "RIGHT", 6, 0) else b:SetPoint("LEFT", controls.specAnchor, "RIGHT", 10, 0) end
		local on = (mode == sp.key) or (sp.key == "main" and (mode == "line:1" or mode == "main"))
			or (sp.pinned and mode == ("line:" .. tostring(sp.index)) and sp.index ~= 1) -- a line chosen before pins
		b:SetOn(on)
		-- Weights-only specs read quieter until chosen.
		if sp.weightsOnly and not on then b.label:SetTextColor(BP.Color("textMuted")) end
		b:Show()
		prevPill = b
	end
	for i = #specs + 1, #controls.specPills do controls.specPills[i]:Hide() end
	-- Hybrid only means something with two FLBiS lines to blend.
	controls.specHybrid:ClearAllPoints()
	controls.specHybrid:SetPoint("LEFT", prevPill, "RIGHT", 6, 0)
	controls.specHybrid:SetShown(flbLines >= 2)
	controls.specHybrid:SetOn(mode == "both")
	if controls.specHybrid:IsShown() then prevPill = controls.specHybrid end
	controls.specSets:ClearAllPoints()
	controls.specSets:SetPoint("LEFT", prevPill, "RIGHT", 6, 0)
	-- Two sets needs two specs: Active is one of the others.
	local distinct = #specs - ((specs[1] and specs[1].follows) and 1 or 0)
	controls.specSets:SetShown(distinct >= 2)
	controls.specSets:SetOn(mode == "sets")
	-- Too many to fit (a druid's four specs, a narrow window): one menu instead.
	local card = controls.card
	local need = 0
	for i = 1, #specs do need = need + controls.specPills[i]:GetWidth() + 6 end
	if controls.specHybrid:IsShown() then need = need + controls.specHybrid:GetWidth() + 6 end
	if controls.specSets:IsShown() then need = need + controls.specSets:GetWidth() + 6 end
	local cw = card:GetWidth() or 0
	local fits = cw < 100 or need <= cw - 28
	if not controls.specMenu then
		controls.specMenu = pill(controls.body, "", function(self)
			local items = {}
			for _, sp in ipairs(BP.AllSpecs()) do
				items[#items + 1] = { text = (sp.spec or sp.label) .. (sp.weightsOnly and "  (weights only)" or ""), func = function() s.specMode = sp.key; syncControls() end }
			end
			if #BP.SpecLines() >= 2 then items[#items + 1] = { text = "Hybrid: one set for every spec line", func = function() s.specMode = "both"; syncControls() end } end
			if #BP.AllSpecs() >= 3 then items[#items + 1] = { text = "Two sets: main and another", func = function()
				s.specMode = "sets"; s.setB = s.setB or BP.DefaultSetB(); syncControls() end } end
			showMenu(self, items)
		end, 120)
		controls.specMenu:SetPoint("LEFT", controls.specAnchor, "RIGHT", 10, 0)
	end
	if fits then
		controls.specMenu:Hide()
	else
		for i = 1, #specs do controls.specPills[i]:Hide() end
		controls.specHybrid:Hide(); controls.specSets:Hide()
		local current = (mode == "both" and "Hybrid") or (mode == "sets" and "Two sets") or nil
		if not current then
			for _, sp in ipairs(specs) do
				if sp.key == mode or (sp.key == "main" and mode == "line:1") then current = sp.spec or sp.label end
			end
		end
		controls.specMenu.label:SetText((current or "Main") .. "  v")
		controls.specMenu:SetWidth(controls.specMenu.label:GetStringWidth() + 22)
		controls.specMenu:SetOn(true)
		controls.specMenu:Show()
	end
	layoutCard()
	frame.subtitle:SetText(subtitle())
	BP.RefreshHeader()
	tabCounts()
	local n = 0
	for _ in pairs(s.skips) do n = n + 1 end
	controls.resetSkips:SetText(n > 0 and ("Reset " .. n .. " skipped") or "")
end

-- Low, Medium and High side by side above the plan (BP.TierTotals): what
-- each would take, every slot at that effort, and Custom while slots are set
-- by hand. Clicking an effort sets every slot to it. Returns the list's next y.
local COMPARE_H = 52 -- (two lines of text with room below at the game's font size)
local COMPARE_SLOT_W = 80
---------------------------------------------------------------------------
-- Reputation to earn: one line per faction, above the picks it unlocks
---------------------------------------------------------------------------

-- How far along a standing you are: your reputation from Neutral toward the
-- standing's bottom (0 below Neutral, 1 when you have it).
function BP.RepFraction(faction, standing)
	local G = BP.RepGates
	local target = G and G.BOTTOM and G.BOTTOM[standing]
	if not (target and target > 0 and G.Value) then return nil end
	local v = G.Value(faction) or 0
	return math.max(0, math.min(1, v / target)), math.max(0, v), target
end

-- The plan's reputations, one per faction: the highest standing any pick
-- wants, the picks it unlocks, and the time to earn it once (it's shared).
-- -> { { faction, name, standing, have, seconds, picks = { entries } } }, most picks first
function BP.RepSummary(p)
	local by, out = {}, {}
	if not (p and p.slots) then return out end
	for _, e in ipairs(p.slots) do
		if e.pick and e.src and not e.have and not e.small then
			for _, need in ipairs(e.src.repNeeds or {}) do
				local key = need.faction or need.name
				if key then
					local f = by[key]
					if not f then
						f = { faction = need.faction, name = need.name, standing = need.standing, have = need.have, seconds = need.seconds or 0, picks = {} }
						by[key] = f
						out[#out + 1] = f
					end
					if (need.standing or 0) > (f.standing or 0) then f.standing, f.seconds = need.standing, need.seconds or f.seconds end
					local seen = false
					for _, x in ipairs(f.picks) do if x == e then seen = true; break end end
					if not seen then f.picks[#f.picks + 1] = e end
				end
			end
		end
	end
	-- The PvP rank, like a faction: the highest any pick needs, climbed once.
	local rank
	for _, e in ipairs(p.slots) do
		local need = e.pick and e.src and not e.have and not e.small and e.src.rankNeed and e.src.rank
		if need then
			if not rank then
				rank = { pvp = true, name = "PvP rank", standing = need, picks = {} }
				out[#out + 1] = rank
			end
			if need > rank.standing then rank.standing = need end
			rank.picks[#rank.picks + 1] = e
		end
	end
	if rank then
		local n = BP.PvPNeed(rank.standing)
		rank.have, rank.seconds, rank.need = BP.PvPRank(), n and n.seconds or 0, n
	end
	-- Skill-ups, one line a profession: the highest skill any craft wants.
	local profs = {}
	for _, e in ipairs(p.slots) do
		local sn = e.pick and e.src and not e.have and not e.small and e.src.skillNeed
		if sn and sn.line then
			local f = profs[sn.line]
			if not f then
				f = { prof = true, line = sn.line, name = (e.src.row and e.src.row.profession) or "Profession", standing = sn.need, picks = {} }
				profs[sn.line] = f
				out[#out + 1] = f
			end
			if sn.need > f.standing then f.standing = sn.need end
			f.picks[#f.picks + 1] = e
		end
	end
	for _, f in pairs(profs) do
		local _, ours, need = BP.SkillPart({ skillLine = f.line, skill = f.standing })
		f.seconds, f.have = ours or 0, need and need.rank or f.standing
	end
	-- Keys and attunements: one line a key, its chain's steps as the bar.
	local keys = {}
	for _, e in ipairs(p.slots) do
		local kn = e.pick and e.src and not e.have and not e.small and e.src.keyNeed
		if kn and kn.inst then
			local f = keys[kn.inst]
			if not f then
				f = { keyLock = true, inst = kn.inst, name = kn.name, sure = kn.sure, seconds = kn.seconds or 0, picks = {} }
				keys[kn.inst] = f
				out[#out + 1] = f
			end
			f.picks[#f.picks + 1] = e
		end
	end
	-- A summoned boss (Lord Valthalak): the chain to its summon, a line too.
	for _, e in ipairs(p.slots) do
		local sn = e.pick and e.src and not e.have and not e.small and e.src.summonNeed
		if sn and sn.inst then
			local f = keys[sn.inst]
			if not f then
				f = { keyLock = true, summon = true, inst = sn.inst, name = sn.name, why = sn.why, sure = true, seconds = sn.seconds or 0, picks = {} }
				keys[sn.inst] = f
				out[#out + 1] = f
			end
			f.picks[#f.picks + 1] = e
		end
	end
	for _, f in pairs(keys) do
		if f.summon and BP.Forever and BP.Forever.SUMMONED and BP.Sets.SummonLeft then
			for _, sm in pairs(BP.Forever.SUMMONED) do
				if sm.key == f.inst then
					local secs, done, at = BP.Sets.SummonLeft(sm)
					f.seconds = secs
					if at then f.have, f.standing = done, at - 1 end
				end
			end
		end
	end
	for _, f in pairs(keys) do
		local lock = not f.summon and BP.Sets and BP.Sets.Lock(f.inst)
		if lock and BP.Sets.HasKey(lock) then f.seconds = 0 end
		local ks = lock and BP.Sets.KeySteps(lock)
		if ks then f.have, f.standing = ks.done, ks.total end
	end
	-- Live: what's left from where you stand now.
	local G = BP.RepGates
	for _, f in ipairs(out) do
		if G and f.faction and G.Need then
			local n = G.Need(f.faction, f.standing)
			f.seconds = n and n.seconds or 0
			f.have = G.StandingOf and G.StandingOf(f.faction) or f.have
		end
	end
	table.sort(out, function(a, b)
		if #a.picks ~= #b.picks then return #a.picks > #b.picks end
		return (a.seconds or 0) > (b.seconds or 0)
	end)
	return out
end

local function commas(n)
	local s = tostring(math.floor(n or 0))
	repeat
		local k
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return s
end
BP.Commas = commas

---------------------------------------------------------------------------
-- Two sets: a plan for your main spec and one for another, switched here
---------------------------------------------------------------------------

local function specLabel(key)
	for _, sp in ipairs(BP.AllSpecs()) do if sp.key == key then return sp.spec or sp.label end end
	return key and key:match("^spec:(.+)$") or "?"
end

-- The two sets' names: { "Shadow", "Holy" }.
function BP.SetNames()
	local s = BP.Settings()
	local all = BP.AllSpecs()
	return { (all[1] and (all[1].spec or all[1].label)) or "Main", specLabel(s.setB or BP.DefaultSetB()) }
end

-- Item ids the other set picks (for "both sets" on a row).
function BP.OtherSetIds()
	local s = BP.Settings()
	if s.specMode ~= "sets" or not BP.SetPlans then return nil end
	local other = BP.SetPlans[(s.activeSet or 1) == 1 and 2 or 1]
	if not other then return nil end
	local ids = {}
	for _, e in ipairs(other.slots or {}) do if e.pick then ids[e.pick.id] = true end end
	return ids
end

-- Talents swapped (or a gear set changed): with Two sets, the set for the
-- spec you're in now becomes the plan, the tracker and route following;
-- the window redraws either way (its line about spec and gear).
BP.On("SPEC", function()
	if BP.ForgetGearSets then BP.ForgetGearSets() end
	local s = BP.Settings()
	local spec = BP.ActiveSpec and BP.ActiveSpec()
	if spec and s.specMode == "sets" and BP.SetPlans then
		for i = 1, 2 do
			local p = BP.SetPlans[i]
			if p and p.spec and tostring(p.spec):lower() == spec and (s.activeSet or 1) ~= i then
				BP.ShowSet(i)
				BP.Note("Your talents are " .. (BP.SetNames()[i] or spec) .. " now: showing that set's plan.")
				break
			end
		end
	end
	if frame and frame:IsShown() and Refresh then Refresh() end
end)

-- Shows set i: its plan becomes the plan (the tracker and route follow it).
function BP.ShowSet(i)
	local s = BP.Settings()
	s.activeSet = i
	local p = BP.SetPlans and BP.SetPlans[i]
	if p then
		plan = p
		BP.LastPlan = p
		pcall(BP.SavePlan, p)
		-- As after an Optimize: the checklist and guides rebuild for this set,
		-- and a route already built follows it.
		if BP.ClearGuideDefs then BP.ClearGuideDefs() end
		if BP.ClearChecklist then BP.ClearChecklist() end
		BP.Fire("PLAN")
		if BP.Settings().route and BP.BuildRoute then
			local ok, id = pcall(BP.BuildRoute, p)
			if ok and id then BP.Print("Route rebuilt for your " .. (BP.SetNames()[i] or "") .. " set.") end
		end
	end
	if Refresh then Refresh() end
end

-- A saved plan (BP.SavePlanAs) shown as the plan, its pins back, with no
-- Optimize: the tracker, checklist and route follow it, as for a set.
function BP.LoadSavedPlan(name)
	local p = BP.RestoreSaved(name)
	if not p then BP.Print("No saved plan called " .. tostring(name) .. ".") return false end
	plan = p
	BP.LastPlan = p
	pcall(BP.SavePlan, p)
	if BP.ClearGuideDefs then BP.ClearGuideDefs() end
	if BP.ClearChecklist then BP.ClearChecklist() end
	BP.Fire("PLAN")
	if BP.Settings().route and BP.BuildRoute then pcall(BP.BuildRoute, p) end
	BP.Print("Showing your saved plan " .. name .. ". Optimize makes a new one; this one stays saved.")
	if Refresh then Refresh() end
	return true
end

local function askPlanName()
	local suggestion = (BP.TargetLevel() >= 60 and "Raid BiS" or ("Level " .. BP.TargetLevel()))
	if not (StaticPopupDialogs and StaticPopup_Show) then
		BP.SavePlanAs(suggestion, plan)
		BP.Print("Plan saved as " .. suggestion .. ".")
		return
	end
	StaticPopupDialogs.BISPATH_SAVEPLAN = StaticPopupDialogs.BISPATH_SAVEPLAN or {
		text = "BiS Path: save this plan as",
		button1 = SAVE or "Save", button2 = CANCEL or "Cancel",
		hasEditBox = 1, maxLetters = 32,
		OnShow = function(self, data)
			local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
			if box then box:SetText(data or ""); box:HighlightText(); box:SetFocus() end
		end,
		OnAccept = function(self)
			local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
			local name = box and box:GetText()
			if BP.SavePlanAs(name, BP.LastPlan) then BP.Print("Plan saved as " .. name:gsub("^%s+", ""):gsub("%s+$", "") .. ".") end
		end,
		EditBoxOnEnterPressed = function(box)
			local dlg = box:GetParent()
			StaticPopupDialogs.BISPATH_SAVEPLAN.OnAccept(dlg)
			dlg:Hide()
		end,
		EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
		timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	}
	StaticPopup_Show("BISPATH_SAVEPLAN", nil, nil, suggestion)
end

-- The Saved plans menu: each saved plan (click: show it), save this one, delete.
local function savedMenu(anchor)
	local items = { { text = "Saved plans", header = true } }
	local list = BP.SavedPlans()
	for _, sp in ipairs(list) do
		items[#items + 1] = { text = sp.name .. (sp.target and ("   ·  level " .. sp.target) or ""),
			color = (plan and plan.savedName == sp.name) and "accent" or nil,
			func = function() BP.LoadSavedPlan(sp.name) end }
	end
	if #list == 0 then items[#items + 1] = { text = "None yet", header = true } end
	items[#items + 1] = { text = "Save this plan…", func = function()
		if not plan then BP.Print("No plan to save: press Optimize first.") return end
		askPlanName()
	end }
	for _, sp in ipairs(list) do
		items[#items + 1] = { text = "Delete " .. sp.name, color = "danger", func = function()
			BP.DeleteSavedPlan(sp.name)
			BP.Print("Deleted the saved plan " .. sp.name .. ".")
		end }
	end
	showMenu(anchor, items)
end

local setsBar
local function setsLine(list, y)
	local s = BP.Settings()
	if s.specMode ~= "sets" then if setsBar then setsBar:Hide() end return y end
	if not setsBar then
		setsBar = CreateFrame("Frame", nil, list)
		setsBar:SetHeight(32)
		setsBar.head = text(setsBar, "caption", "textMuted")
		setsBar.head:SetPoint("LEFT", 10, 0)
		setsBar.head:SetText("YOUR SETS")
		setsBar.tabs = {}
		for i = 1, 2 do
			local b = pill(setsBar, "", function()
				if (s.activeSet or 1) == i and i == 2 then
					-- The second set's spec: any other spec of yours.
					local items = {}
					for _, sp in ipairs(BP.AllSpecs()) do
						if sp.key ~= "main" then
							items[#items + 1] = { text = (sp.spec or sp.label) .. (sp.weightsOnly and "  (weights only)" or ""), func = function()
								s.setB = sp.key
								if BP.SetPlans then BP.SetPlans[2] = nil end
								BP.Print("Second set: " .. (sp.spec or sp.label) .. ". Optimize to plan it.")
								syncControls()
							end }
						end
					end
					showMenu(setsBar.tabs[2], items)
				else
					BP.ShowSet(i)
				end
			end, 110)
			b:SetScript("OnEnter", function(self)
				local nm = BP.SetNames()
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine(nm[i] .. " set")
				if i == 1 then
					GameTooltip:AddLine("Your main spec in Forever Leveling BiS.", 0.8, 0.8, 0.8, true)
				else
					GameTooltip:AddLine("Click while it's shown to pick another spec for this set.", 0.8, 0.8, 0.8, true)
				end
				GameTooltip:AddLine("The tracker, checklist and route follow the set on show.", 0.6, 0.6, 0.6, true)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			setsBar.tabs[i] = b
		end
		setsBar.tabs[1]:SetPoint("LEFT", 96, 0)
		setsBar.tabs[2]:SetPoint("LEFT", setsBar.tabs[1], "RIGHT", 6, 0)
		setsBar.info = text(setsBar, "small", "textDim")
		setsBar.info:SetPoint("LEFT", setsBar.tabs[2], "RIGHT", 14, 0)
	end
	local names = BP.SetNames()
	local active = s.activeSet or 1
	for i = 1, 2 do
		local b = setsBar.tabs[i]
		b.label:SetText(names[i] .. " set" .. ((i == 2 and active == 2) and "  v" or ""))
		b:SetWidth(b.label:GetStringWidth() + 22)
		b:SetOn(active == i)
	end
	local p1, p2 = BP.SetPlans and BP.SetPlans[1], BP.SetPlans and BP.SetPlans[2]
	if p1 and p2 then
		local ids, shared, n1, n2 = {}, 0, 0, 0
		for _, e in ipairs(p1.slots) do if e.pick and not e.have then ids[e.pick.id] = true; n1 = n1 + 1 end end
		for _, e in ipairs(p2.slots) do if e.pick and not e.have then n2 = n2 + 1; if ids[e.pick.id] then shared = shared + 1 end end end
		setsBar.info:SetText(string.format("%s: %d picks  ·  %s: %d  ·  %s",
			names[1], n1, names[2], n2, colored("npc", shared .. " in both")))
	else
		setsBar.info:SetText(colored("warning", "Optimize to plan both sets"))
	end
	setsBar:ClearAllPoints()
	setsBar:SetPoint("TOPLEFT", 0, -(y + 2)); setsBar:SetPoint("TOPRIGHT", 0, -(y + 2))
	setsBar:Show()
	return y + 38
end

-- What a spec line's gains compare with, in words (FLBiS's compare setting).
function BP.CompareText(compare)
	if compare == "worn" or compare == nil then return "what you wear" end
	if compare == "bags" then return "the best you carry" end
	if compare == "bank" then return "the best you carry or bank" end
	if compare == "set" then return "a gear set" end
	return tostring(compare)
end

-- Gains that look like they're measured against another spec's gear: the plan
-- compares with what you wear, and the middle pick is over 150% better than
-- it (Shadow gains while you wear your healing set). -> warning text | nil
BP.WRONG_GEAR_PCT = 150
function BP.WrongGearWarning(p)
	if not (p and p.slots) then return nil end
	local pcts = {}
	for _, e in ipairs(p.slots) do
		if e.pick and e.gainPct and not e.have and not e.small then pcts[#pcts + 1] = e.gainPct end
	end
	if #pcts < 4 then return nil end
	table.sort(pcts)
	local mid = pcts[math.floor((#pcts + 1) / 2)]
	if mid < BP.WRONG_GEAR_PCT then return nil end
	-- Only when the plan's line compares with what you wear.
	local mode = p.specMode or "main"
	-- A spec scored by weights alone always compares with what you wear.
	local wspec = mode:match("^spec:(.+)$")
	if wspec then
		return string.format("Gains look high (the middle pick is +%d%%): are you wearing another spec's gear? %s compares with what you wear.",
			math.floor(mid + 0.5), (wspec:gsub("^%l", string.upper))), (wspec:gsub("^%l", string.upper))
	end
	local lines = BP.SpecLines()
	local idx = tonumber(mode:match("^line:(%d+)$")) or 1
	local line = lines[idx] or lines[1]
	if line and line.compare and line.compare ~= "worn" then return nil end
	-- The plain spec name: FLBiS's label can carry an icon, wrong mid-sentence.
	local name = (line and line.spec) or (p.lines and p.lines[1] and p.lines[1].label) or "this spec"
	return string.format("Gains look high (the middle pick is +%d%%): are you wearing another spec's gear? %s compares with what you wear.",
		math.floor(mid + 0.5), name), name
end

-- Your talents and gear against the plan: a plan made for the other spec
-- (Optimize, or plan both with Two sets), or the other spec's gear set on
-- (one click puts yours on).
local function specName(spec) spec = tostring(spec or ""); return (BP.SPEC_NAMES and BP.SPEC_NAMES[spec:lower()]) or (spec:gsub("^%l", string.upper)) end
function BP.SpecMismatch(p)
	local st = BP.SpecState and BP.SpecState()
	if not (st and st.spec) then return nil end
	local s = BP.Settings()
	if p and p.spec and s.specMode ~= "sets" and BP.EffectiveSpecMode() == "main"
		and tostring(p.spec):lower() ~= st.spec then
		return "plan", string.format("This plan is for %s; your talents are %s now. Optimize for %s, or plan both with Two sets.",
			specName(p.spec), specName(st.spec), specName(st.spec)), st
	end
	-- Pinned to a spec your talents aren't on: said, not warned (you chose it).
	local pin = BP.PinnedSpec and BP.PinnedSpec()
	if pin and pin:lower() ~= st.spec then
		return "pin", string.format("Planning for %s (pinned)  ·  your talents are %s now. Spec: As FLBiS follows its spec, or click the amber chip above.",
			specName(pin), specName(st.spec)), st
	end
	if st.set and not st.setOn and st.wearing and st.wearingSpec ~= st.spec then
		return "gear", string.format("You're wearing your %s set (%s) with %s talents. Click to put on %s.",
			specName(st.wearingSpec), st.wearing.name, specName(st.spec), st.set.name), st
	end
	return nil
end

local function specLine(list, y)
	local kind, msg, st = BP.SpecMismatch(plan)
	if not controls.specWarn then
		local b = CreateFrame("Button", nil, list)
		b:SetHeight(26)
		b.label = text(b, "small", "warning")
		b.label:SetPoint("LEFT", 10, 0); b.label:SetPoint("RIGHT", -10, 0)
		b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.05)
		b:SetScript("OnClick", function(self)
			if self.kind == "plan" then BP.RunOptimize()
			elseif self.kind == "gear" and self.st and self.st.set and C_EquipmentSet and C_EquipmentSet.UseEquipmentSet then
				if InCombatLockdown and InCombatLockdown() then BP.Print("Not in combat: put your set on once you're out of it."); return end
				pcall(C_EquipmentSet.UseEquipmentSet, self.st.set.id)
			end
		end)
		controls.specWarn = b
	end
	local b = controls.specWarn
	if not kind then b:Hide(); return y end
	b.kind, b.st = kind, st
	local tone = kind == "pin" and "textMuted" or "warning"
	b.label:SetTextColor(BP.Color(tone))
	b.label:SetText(BP.InlineIcon(kind == "plan" and "reload" or "info", 12, tone) .. "  " .. msg)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", 0, -(y + 4)); b:SetPoint("TOPRIGHT", 0, -(y + 4))
	b:Show()
	return y + 30
end

local function wrongGearLine(list, y)
	local warn, name = BP.WrongGearWarning(plan)
	if not controls.gearWarn then
		local b = CreateFrame("Button", nil, list)
		b:SetHeight(26)
		b.label = text(b, "small", "warning")
		b.label:SetPoint("LEFT", 10, 0)
		b.label:SetPoint("RIGHT", -10, 0)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine("Gains are measured against the wrong gear")
			GameTooltip:AddLine("Each pick's gain is how much better it is than what you have. " .. tostring(self.spec)
				.. " compares with what you're wearing, so in another spec's gear every " .. tostring(self.spec) .. " item looks like a big upgrade.", 1, 1, 1, true)
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine("To fix it: put on your " .. tostring(self.spec) .. " gear and Optimize again, or in Forever Leveling BiS save it as a gear set and have "
				.. tostring(self.spec) .. " compare with that set.", 0.8, 0.8, 0.8, true)
			GameTooltip:AddLine("The picks themselves are fine: only the gain column is off.", 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		controls.gearWarn = b
	end
	local b = controls.gearWarn
	if not warn then b:Hide(); return y end
	b.spec = name
	b.label:SetText(BP.InlineIcon("info", 12, "warning") .. "  " .. warn)
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", 0, -(y + 4)); b:SetPoint("TOPRIGHT", 0, -(y + 4))
	b:Show()
	return y + 30
end

local REP_CHIP_H, REP_CHIP_GAP = 52, 8
local repLines = {}
function BP.UI_RepLines() return repLines end

local function repStrip(list, y)
	local reps = BP.RepSummary(plan)
	if controls.repHead then controls.repHead:Hide(); controls.repGlyph:Hide(); controls.repRule:Hide() end
	for _, l in ipairs(repLines) do l:Hide() end
	if #reps == 0 then return y end
	if not controls.repHead then
		-- A section head as the Dungeons tab's: a glyph, the title, a hairline.
		controls.repHead = text(list, "label", "text")
		controls.repGlyph = list:CreateTexture(nil, "ARTWORK")
		controls.repGlyph:SetSize(14, 14)
		controls.repGlyph:SetTexture(MEDIA .. "icon-rep")
		controls.repGlyph:SetVertexColor(BP.Color("textDim"))
		controls.repRule = tex(list, "ARTWORK", "text", 0.08)
		controls.repRule:SetHeight(1)
	end
	controls.repHead:ClearAllPoints()
	controls.repGlyph:ClearAllPoints()
	controls.repGlyph:SetPoint("TOPLEFT", 10, -(y + 8))
	controls.repHead:SetPoint("LEFT", controls.repGlyph, "RIGHT", 8, 0)
	controls.repRule:ClearAllPoints()
	controls.repRule:SetPoint("TOPLEFT", 10, -(y + 26)); controls.repRule:SetPoint("RIGHT", list, "RIGHT", -10, 0)
	controls.repGlyph:Show(); controls.repRule:Show()
	local has = {}
	for _, f in ipairs(reps) do has[f.keyLock and "KEYS" or f.pvp and "PVP RANK" or f.prof and "SKILL" or "REPUTATION"] = true end
	local kinds = {}
	for _, k in ipairs({ "REPUTATION", "PVP RANK", "SKILL", "KEYS" }) do if has[k] then kinds[#kinds + 1] = k end end
	local title = #kinds > 1 and (table.concat(kinds, ", ", 1, #kinds - 1) .. " AND " .. kinds[#kinds]) or kinds[1]
	controls.repHead:SetText("Grind first: " .. title:lower() .. "  " .. colored("textMuted", "once, for every pick it unlocks"))
	controls.repHead:Show()
	y = y + 32
	-- Chips, three to a row (two in a narrow window).
	local listW = list:GetWidth() or 0
	if listW <= 0 then listW = 600 end
	local cols = listW < 460 and 2 or 3
	local chipW = (listW - 20 - (cols - 1) * REP_CHIP_GAP) / cols
	local STAND = BP.RepGates and BP.RepGates.STANDING_NAME or {}
	for i, f in ipairs(reps) do
		local l = repLines[i]
		if not l then
			l = CreateFrame("Button", nil, list)
			l:SetHeight(REP_CHIP_H)
			l.hl = l:CreateTexture(nil, "HIGHLIGHT"); l.hl:SetAllPoints(); l.hl:SetColorTexture(1, 1, 1, 0.05)
			-- A chip: the name, its time and picks, a bar along the bottom.
			l.bg = tex(l, "BACKGROUND", "panelAlt"); l.bg:SetAllPoints()
			l.name = text(l, "body", "text")
			l.name:SetPoint("TOPLEFT", 10, -7); l.name:SetPoint("RIGHT", -8, 0)
			l.name:SetWordWrap(false)
			l.info = text(l, "small", "textDim")
			l.info:SetPoint("TOPLEFT", l.name, "BOTTOMLEFT", 0, -3); l.info:SetPoint("RIGHT", -8, 0)
			l.info:SetWordWrap(false)
			l.bar = progressBar(l, 4)
			l.bar.track:SetPoint("BOTTOMLEFT", 10, 7); l.bar.track:SetPoint("RIGHT", -10, 0)
			l:SetScript("OnClick", function(self)
				local g = self.rep
				if g and g.pvp then
					BP.Print("Rank points come from battlegrounds (a win counts four times a loss), Field of Honor quests and world PvP.")
					return
				end
				if g and g.prof then
					BP.Print((g.name or "The profession") .. " " .. g.standing .. ": Polestar's profession guides level it, trainer to trainer.")
					return
				end
				if g and g.summon then selectTab("guide") return end -- the Tier 0.5 chain is on the Checklist
				if g and g.keyLock then
					BP.OpenJournal(g.inst == "onyxias-lair" and "raid" or "dungeon", g.inst)
					return
				end
				local gid = g and BP.RepGuide and BP.RepGuide(g.faction, g.name)
				if gid and BP.OpenPolestarGuide then BP.OpenPolestarGuide(gid)
				else BP.Print("Polestar has no reputation guide for " .. tostring(g and g.name or "it") .. ".") end
			end)
			l:SetScript("OnEnter", function(self)
				local g = self.rep
				if not g then return end
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				GameTooltip:AddLine(g.name or "?")
				GameTooltip:AddLine((g.summon and "The summon" or g.keyLock and "The key" or g.pvp and ("Rank " .. g.standing) or g.prof and ("Skill " .. g.standing) or (STAND[g.standing] or "?")) .. " unlocks " .. #g.picks .. (#g.picks == 1 and " pick" or " picks") .. ":", 0.8, 0.8, 0.8)
				for _, e in ipairs(g.picks) do
					GameTooltip:AddDoubleLine("   " .. itemName(e.pick.id), e.slot and e.slot.label or "", itemColor(e.pick.id))
				end
				if g.prof and g.seconds > 0 then
					GameTooltip:AddLine("~" .. BP.EffortText(g.seconds):gsub("^~", "") .. " at about " .. math.floor(3600 / BP.SKILL_SECONDS + 0.5) .. " skill points an hour, materials included (estimated)", 0.6, 0.6, 0.6, true)
				end
				if g.pvp and g.need then
					GameTooltip:AddLine("~" .. BP.EffortText(g.seconds):gsub("^~", "") .. " at about " .. BP.RANK_POINTS_PER_HOUR .. " rank points an hour of battlegrounds (estimated)", 0.6, 0.6, 0.6, true)
					GameTooltip:AddLine("Rank " .. g.standing .. " opens in week " .. (g.need.week or "?") .. " of the season, whatever your points: each week raises the highest rank anyone can reach.", 0.6, 0.6, 0.6, true)
					GameTooltip:AddLine("Ranks are fixed points on Forever, the same for everyone, and never spent.", 0.6, 0.6, 0.6, true)
				end
				if g.seconds and g.seconds > 0 and BP.RepGates and BP.RepGates.RateText and g.faction then
					GameTooltip:AddLine("~" .. BP.EffortText(g.seconds):gsub("^~", "") .. " at " .. BP.RepGates.RateText(g.faction, g.have) .. " (estimated)", 0.6, 0.6, 0.6, true)
				end
				if self.numbers then GameTooltip:AddLine(self.numbers, 0.8, 0.8, 0.8) end
				GameTooltip:AddLine("Earned once: each pick's time counts it, but you only grind it one time. Times are estimates.", 0.6, 0.6, 0.6, true)
				if g.summon then
					if g.why then GameTooltip:AddLine(g.why, 1, 0.6, 0.2, true) end
					GameTooltip:AddLine("Click: the Tier 0.5 chain, on the Checklist", BP.Color("accent"))
				elseif g.keyLock then
					if g.sure == false then GameTooltip:AddLine("Classic needs this key; Forever hasn't confirmed it yet.", 1, 0.6, 0.2, true) end
					GameTooltip:AddLine("Click: the key's steps, in the Dungeons tab", BP.Color("accent"))
				elseif not (g.pvp or g.prof) then GameTooltip:AddLine("Click: Polestar's reputation guide", BP.Color("accent")) end
				GameTooltip:Show()
			end)
			l:SetScript("OnLeave", function() GameTooltip:Hide() end)
			repLines[i] = l
		end
		l.rep = f
		l:ClearAllPoints()
		local col, rowN = (i - 1) % cols, math.floor((i - 1) / cols)
		l:SetPoint("TOPLEFT", 10 + col * (chipW + REP_CHIP_GAP), -(y + rowN * (REP_CHIP_H + REP_CHIP_GAP)))
		l:SetWidth(chipW)
		local frac, value, target
		if f.pvp then
			value, target = BP.PvPPoints(), BP.PVP_RANK_POINTS[f.standing] or 1
			frac = math.max(0, math.min(1, value / target))
		elseif f.prof then
			value, target = f.have or 0, f.standing
			frac = target > 0 and math.max(0, math.min(1, value / target)) or 1
		elseif f.keyLock then
			frac = (f.standing or 0) > 0 and (f.have or 0) / f.standing or 0
		else
			frac, value, target = BP.RepFraction(f.faction, f.standing)
		end
		local done = f.seconds <= 0
		if f.keyLock then
			l.name:SetText(colored("text", f.name or "?") .. colored("textMuted", (f.standing and ("  step " .. math.min((f.have or 0) + 1, f.standing) .. " of " .. f.standing) or "")))
		elseif f.prof then
			l.name:SetText(colored("text", f.name or "?") .. colored("textMuted", "  " .. ((f.have or 0) > 0 and f.have or "none") .. " to ")
				.. colored(done and "success" or "warning", tostring(f.standing)))
		elseif f.pvp then
			l.name:SetText(colored("text", "PvP rank") .. colored("textMuted", "  " .. ((f.have or 0) > 0 and f.have or "none") .. " to ")
				.. colored(done and "success" or "warning", tostring(f.standing)))
		else
			l.name:SetText(colored("text", f.name or "?") .. colored("textMuted", "  " .. (STAND[f.have] or "?") .. " to ")
				.. colored(done and "success" or "warning", STAND[f.standing] or "?"))
		end
		l.info:SetText((done and colored("success", "done") or BP.EffortText(f.seconds))
			.. ((f.pvp and not done and f.need) and colored("textMuted", "  ·  week " .. f.need.week .. "+") or "")
			.. colored("textMuted", "  ·  " .. #f.picks .. (#f.picks == 1 and " pick" or " picks"))
			.. ((f.keyLock and f.sure == false) and colored("warning", "  ·  maybe") or ""))
		l.numbers = value and target and (commas(value) .. " / " .. commas(target)) or nil
		l.bar:Set(frac or 0, done and "success" or "warning")
		l:Show()
	end
	local rowsN = math.ceil(#reps / cols)
	return y + rowsN * (REP_CHIP_H + REP_CHIP_GAP) + 4
end

-- The road to 60: gearing's five stages in a row, how many of your worn
-- pieces are at each, and the one most of them have reached. Newcomers don't
-- know the road exists; each stage says what it is and opens where to get it.
local LADDER_H = 46
local LADDER_TIP = {
	leveling = { "Quest rewards and drops you pick up on the way to 60, mostly green (uncommon) items.",
		"Swap them out as soon as you can: the plan below lists what to get next, slot by slot." },
	blues = { "Rare (blue) items from level-60 dungeons such as Stratholme, Scholomance and Blackrock Spire, and from their quests. The best of them is called your pre-raid best in slot (BiS).",
		"Click to open your plan's dungeon runs, each with what it drops for you." },
	d1 = { "Your class's blue dungeon set (Dungeon Set 1), eight pieces from the same level-60 dungeons. Wearing more pieces turns on set bonuses.",
		"Click to see your set: each piece, where it drops, and which you have." },
	t05 = { "Tier 0.5: a quest chain from level 58 upgrades your Dungeon Set 1 pieces, in four stages, into a stronger set.",
		"Click to see the steps: who to talk to, what to bring and what it costs." },
	raid = { "Epic (purple) gear from raids such as Onyxia's Lair, done with a raid group.",
		"Click to open your plan's runs, each with what it drops for you." },
}

function BP.OpenJournal(kind, setId)
	local J = BP.Journal
	if not (J and J.state and frame) then return end
	J.state.kind, J.state.query, J.state.open = (kind == "sets") and "sets" or (kind == "raid") and "raids" or "plan", nil, nil
	if kind == "raid" then
		-- The Raids view, on the raid asked for, else the one your plan's raid
		-- gear drops in (its first, with the most picks).
		local sel = setId
		if not sel and J.RaidList then
			local best
			for _, e in ipairs(J.RaidList()) do if (e.picks or 0) > 0 and (not best or e.picks > best.picks) then best = e end end
			sel = best and best.key or nil
		end
		J.state.sel = sel
	-- A place opened from elsewhere joins the list, even when the plan doesn't run it.
	elseif kind == "sets" then J.state.set = setId or J.state.set else J.state.sel, J.state.extra = setId, setId end
	selectTab((kind == "sets" and "sets") or (kind == "raid" and "raids") or "dungeons")
end

local function ladderClick(key)
	local Sets = BP.Sets
	if key == "blues" then BP.OpenJournal("dungeon")
	elseif key == "raid" then
		-- Not attuned to Onyxia yet: open on her, where the steps are.
		local ony = Sets and Sets.Lock and Sets.Lock("onyxias-lair")
		BP.OpenJournal("raid", (ony and not Sets.HasKey(ony)) and "onyxias-lair" or nil)
	elseif key == "d1" or key == "t05" then
		local d1, t05 = nil, nil
		if Sets then d1, t05 = Sets.MyUpgradeSets() end
		BP.OpenJournal("sets", key == "d1" and d1 and d1.id or (t05 and t05.id))
	end
end

local function ladderStrip(list, y)
	local Sets = BP.Sets
	local L = controls.ladder
	local lad = Sets and Sets.Ladder and Sets.Ladder()
	if not (lad and lad.worn > 0) then
		if L then L:Hide() end
		return y
	end
	if not L then
		L = CreateFrame("Frame", nil, list)
		L:SetHeight(LADDER_H - 8)
		L.steps = {}
		for i, st in ipairs(Sets.LADDER) do
			local b = CreateFrame("Button", nil, L)
			b.key = st.key
			b.bg = tex(b, "BACKGROUND", "panelAlt")
			b.bg:SetAllPoints()
			b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.05)
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetSize(16, 16)
			b.icon:SetPoint("LEFT", 10, 0)
			b.icon:SetTexture(MEDIA .. st.icon)
			b.label = text(b, "label", "text")
			b.label:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, 6)
			b.label:SetPoint("RIGHT", -6, 0)
			b.label:SetWordWrap(false)
			b.sub = text(b, "small", "textMuted")
			b.sub:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -2)
			b.sub:SetPoint("RIGHT", -6, 0)
			b.sub:SetWordWrap(false)
			-- The road's direction: a chevron in the gap before each stage.
			if i > 1 then
				b.arrow = b:CreateTexture(nil, "ARTWORK")
				b.arrow:SetSize(8, 8)
				b.arrow:SetPoint("RIGHT", b, "LEFT", -1, 0)
				b.arrow:SetTexture(MEDIA .. "chevron-right")
				b.arrow:SetVertexColor(BP.Color("textMuted"))
			end
			b:SetScript("OnClick", function(self) ladderClick(self.key) end)
			b:SetScript("OnEnter", function(self)
				local tip = LADDER_TIP[self.key]
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				GameTooltip:AddLine(self.title or "")
				if self.n then
					GameTooltip:AddLine(self.n == 0 and "None of your gear yet." or (self.n .. (self.n == 1 and " piece" or " pieces") .. " of your gear."), 1, 0.82, 0)
				end
				GameTooltip:AddLine(tip[1], 0.8, 0.8, 0.8, true)
				local ony = self.key == "raid" and BP.Sets and BP.Sets.Lock("onyxias-lair")
				if ony then
					if BP.Sets.HasKey(ony) then
						GameTooltip:AddLine("You're attuned to Onyxia's Lair.", BP.Color("success"))
					else
						GameTooltip:AddLine("Onyxia's Lair needs an attunement first, the Drakefire Amulet. Click to see the steps.", 1, 0.6, 0.2, true)
					end
				end
				GameTooltip:AddLine(tip[2], 0.6, 0.6, 0.6, true)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			L.steps[i] = b
		end
		controls.ladder = L
	end
	local d1 = Sets.MyUpgradeSets()
	local gap = 12
	local n = #L.steps
	local w = math.floor(((list:GetWidth() or 600) - gap * (n - 1)) / n)
	for i, b in ipairs(L.steps) do
		local st = lad.steps[i]
		local here, past = i == lad.here, i < lad.here
		b.n, b.title = st.n, (st.key == "d1" and d1 and d1.name) and (st.label .. ": " .. d1.name) or st.label
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", (i - 1) * (w + gap), 0)
		b:SetSize(w, LADDER_H - 8)
		b.label:SetText(w >= 130 and st.label or st.short)
		b.label:SetTextColor(BP.Color(here and "accent" or (past and "textDim" or "text")))
		b.icon:SetVertexColor(BP.Color(here and "accent" or (past and "success" or "textDim")))
		if here then
			b.sub:SetText(colored("accent", "You're here") .. (st.n > 0 and colored("textMuted", "  ·  " .. st.n) or ""))
		elseif i == lad.here + 1 then
			b.sub:SetText(colored("text", "Next") .. (st.n > 0 and colored("textMuted", "  ·  " .. st.n) or ""))
		else
			b.sub:SetText(st.n > 0 and (st.n .. (st.n == 1 and " piece" or " pieces")) or (past and "" or "Later"))
		end
		local r, g, bb = BP.Color(here and "accent" or "panelAlt")
		b.bg:SetColorTexture(r, g, bb, here and 0.16 or 1)
		BP.Border(b, r, g, bb, here and 0.7 or 0.12)
		b:Show()
	end
	L:ClearAllPoints()
	L:SetPoint("TOPLEFT", 0, -y)
	L:SetPoint("TOPRIGHT", 0, -y)
	L:Show()
	return y + LADDER_H
end

local function compareStrip(list, y)
	local totals = BP.TierTotals(plan)
	local hasTiers = false
	for _, en in ipairs(plan.slots) do if en.tiers then hasTiers = true; break end end
	local c = controls.compare
	if not (totals and hasTiers) then
		if c then c:Hide(); if c.toggle then c.toggle:Hide() end end
		return y
	end
	if not c then
		c = CreateFrame("Frame", nil, list)
		c:SetHeight(COMPARE_H)
		c.cards = {}
		for i, key in ipairs({ "low", "medium", "high", "custom" }) do
			local b = CreateFrame("Button", nil, c)
			b.key = key
			b.bg = tex(b, "BACKGROUND", "panelAlt")
			b.bg:SetAllPoints()
			b.title = text(b, "label", "text")
			b.title:SetPoint("TOPLEFT", 10, -7)
			b.line1 = text(b, "small", "textDim")
			b.line1:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -3)
			b.line1:SetPoint("RIGHT", -8, 0)
			b.line1:SetWordWrap(false)
			b.line2 = text(b, "small", "textMuted")
			b.line2:SetPoint("TOPLEFT", b.line1, "BOTTOMLEFT", 0, -2)
			b.line2:SetPoint("RIGHT", -8, 0)
			b.line2:SetWordWrap(false)
			b:SetScript("OnClick", function(self)
				if self.key == "custom" then return end
				chooseAll(self.key)
			end)
			b:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_TOP")
				if self.key == "custom" then
					GameTooltip:AddLine("Custom: your plan as it is")
					GameTooltip:AddLine(BP.CustomSlotCount() .. " slots have an effort of their own; the rest follow the window's ("
						.. BP.EFFORT_LABEL[BP.Settings().effort] .. "). Click a slot's effort to change it, or an effort here to set every slot.", 0.7, 0.7, 0.7, true)
				else
					GameTooltip:AddLine(BP.EFFORT_LABEL[self.key] .. " effort for every slot")
					local h = BP.EFFORT_HOURS[self.key]
					GameTooltip:AddLine(h == math.huge and "Each slot's best item, however long it takes." or
						("Each slot's best item that takes up to ~" .. h .. " h."), 0.7, 0.7, 0.7, true)
					GameTooltip:AddLine("Times count shared runs once and include getting there between steps. Click to plan every slot at this effort"
						.. (BP.CustomSlotCount() > 0 and " (clears the slots you set by hand)." or "."), 0.6, 0.6, 0.6, true)
				end
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			c.cards[i] = b
		end
		controls.compare = c
	end
	local custom = plan.slotEffort and next(plan.slotEffort) ~= nil
	local grid = BP.Settings().compareView
	local shown = {}
	for _, b in ipairs(c.cards) do
		if b.key ~= "custom" or (custom and not grid) then shown[#shown + 1] = b else b:Hide() end
	end
	-- In the by-slot view the cards head the columns, after the slot names.
	local gap, x0 = 6, grid and COMPARE_SLOT_W or 0
	local w = math.floor(((list:GetWidth() or 600) - x0 - gap * (#shown - 1)) / #shown)
	c.colX, c.colW = {}, w
	for i, b in ipairs(shown) do
		c.colX[b.key] = x0 + (i - 1) * (w + gap)
		local t = totals[b.key]
		local on = (b.key == "custom" and custom) or (not custom and b.key == plan.effort)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", x0 + (i - 1) * (w + gap), 0)
		b:SetSize(w, COMPARE_H - 8)
		b.title:SetText(b.key == "custom" and "Custom" or BP.EFFORT_LABEL[b.key])
		b.title:SetTextColor(BP.Color(on and "accent" or "text"))
		local bits = { string.format("%d picks", t.count), BP.EffortText(t.seconds),
			t.avgPct and string.format("avg +%d%%", math.floor(t.avgPct + 0.5)) or string.format("+%.0f gain", t.value) }
		if t.gold > 0 then bits[#bits + 1] = BP.Money(t.gold) end
		b.line1:SetText(table.concat(bits, "  ·  "))
		b.line2:SetText("")
		local r, g, bb = BP.Color(on and "accent" or "panelAlt")
		b.bg:SetColorTexture(r, g, bb, on and 0.16 or 1)
		BP.Border(b, r, g, bb, on and 0.7 or 0.12)
		b:Show()
	end
	c:ClearAllPoints()
	c:SetPoint("TOPLEFT", 0, -y)
	c:SetPoint("TOPRIGHT", 0, -y)
	c:Show()
	y = y + COMPARE_H
	-- The switch between the plan and every slot side by side.
	if not c.toggle then
		c.toggle = pill(list, "", function() local st = BP.Settings(); st.compareView = not st.compareView or nil; Refresh() end)
		c.toggle:SetHeight(28)
		-- Above anything else in the list, so it's always there to click back.
		local lv = list.GetFrameLevel and list:GetFrameLevel()
		if lv and c.toggle.SetFrameLevel then c.toggle:SetFrameLevel(lv + 20) end
		BP.Font(c.toggle.label, "label")
	end
	c.toggle.label:SetText(grid and (inlineIcon("chevron-left", 10, "accent") .. "  Back to the plan")
		or ("Every slot at each effort  " .. inlineIcon("chevron-right", 10, "accent")))
	c.toggle:SetOn(grid and true or false)
	c.toggle:ClearAllPoints()
	c.toggle:SetPoint("TOPLEFT", 0, -(y + 2)); c.toggle:SetWidth(c.toggle.label:GetStringWidth() + 32)
	c.toggle:Show()
	return y + 38
end

-- By-slot view: a row per slot, its Low, Medium and High picks in the
-- columns under the cards; the one the plan uses is marked, and a click
-- uses another (chooseTier: at once).
local compareRows = {}
local function tierCell(parent)
	local b = CreateFrame("Button", nil, parent)
	b.bg = tex(b, "BACKGROUND", "panelAlt")
	b.bg:SetAllPoints()
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(22, 22)
	b.icon:SetPoint("LEFT", 6, 0)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.name = text(b, "small", "text")
	b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 1)
	b.name:SetPoint("RIGHT", -6, 0)
	b.name:SetWordWrap(false)
	b.info = text(b, "caption", "textMuted")
	b.info:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, -1)
	b.info:SetPoint("RIGHT", -6, 0)
	b.info:SetWordWrap(false)
	b:SetScript("OnClick", function(self)
		if self.entry and self.option then chooseTier(self.entry, self.tier) end
	end)
	b:SetScript("OnEnter", function(self)
		if not self.option then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.option.id)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("|c" .. BP.Hex("accent") .. "BiS Path|r  ·  " .. self.entry.slot.label .. " at " .. BP.EFFORT_LABEL[self.tier] .. " effort")
		GameTooltip:AddLine(sourceText(self.option.src), 1, 1, 1, true)
		GameTooltip:AddDoubleLine("Time", BP.EffortText(self.option.src and self.option.src.seconds), 0.7, 0.7, 0.7, 1, 1, 1)
		if self.option.src and (self.option.src.gold or 0) > 0 then GameTooltip:AddDoubleLine("Gold", BP.Money(self.option.src.gold), 0.7, 0.7, 0.7, 1, 1, 1) end
		GameTooltip:AddLine(self.used and "The plan uses this one." or "Click: use this one for " .. self.entry.slot.label, 0.6, 0.6, 0.6)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function fillCompare(list, y)
	local c = controls.compare
	for _, r in ipairs(compareRows) do r:Hide() end
	local n = 0
	for _, e in ipairs(plan.slots) do
		if not e.empty then
			n = n + 1
			local r = compareRows[n]
			if not r then
				r = CreateFrame("Frame", nil, list)
				r:SetHeight(ROW_H)
				r.stripe = tex(r, "BACKGROUND", "panelAlt", 0.55)
				r.stripe:SetAllPoints()
				r.slot = text(r, "small", "textMuted")
				r.slot:SetPoint("LEFT", 10, 0)
				r.slot:SetWidth(COMPARE_SLOT_W - 14)
				r.cells = {}
				for _, t in ipairs(BP.EFFORTS) do r.cells[t] = tierCell(r) end
				compareRows[n] = r
			end
			r.stripe:SetShown(n % 2 == 0)
			r.slot:SetText(e.custom and (e.slot.label .. "\n" .. colored("accent", BP.EFFORT_LABEL[e.effort])) or e.slot.label)
			local prev, prevT
			for _, t in ipairs(BP.EFFORTS) do
				local cell, o = r.cells[t], e.tiers and e.tiers[t]
				cell.entry, cell.tier, cell.option = e, t, o
				cell.used = (e.effort == t) and e.pick ~= nil and o ~= nil and e.pick.id == o.id
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", r, "TOPLEFT", (c.colX and c.colX[t]) or 0, -3)
				cell:SetSize(c.colW or 180, ROW_H - 6)
				if o then
					cell.icon:SetTexture(itemIcon(o.id)); cell.icon:Show()
					-- The same item as the effort before: said so, dimmed.
					local same = prev and prev.id == o.id
					cell.name:SetText(same and colored("textMuted", "same as " .. BP.EFFORT_LABEL[prevT]) or itemName(o.id))
					if not same then cell.name:SetTextColor(itemColor(o.id)) end
					local gain = o.have and "have" or (o.gainPct and string.format("+%d%%", math.floor(o.gainPct + 0.5))) or (o.newSlot and "new") or ""
					cell.info:SetText(string.format("%d%%  ·  %s  ·  %s", math.floor((o.pct or 1) * 100 + 0.5), BP.EffortText(o.src and o.src.seconds), gain))
					cell:SetAlpha(same and 0.6 or 1)
				else
					cell.icon:Hide()
					cell.name:SetText(colored("textMuted", "nothing fits"))
					cell.info:SetText("")
					cell:SetAlpha(0.6)
				end
				local on = e.effort == t
				local cr, cg, cb = BP.Color(on and "accent" or "panelAlt")
				cell.bg:SetColorTexture(cr, cg, cb, on and 0.16 or 0.6)
				BP.Border(cell, cr, cg, cb, on and 0.7 or 0)
				cell:Show()
				if o and not (prev and prev.id == o.id) then prev, prevT = o, t end
			end
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("TOPRIGHT", 0, -y)
			r:Show()
			y = y + ROW_H
		end
	end
	return y
end

-- The compare strip's cards by effort, for the tests.
function BP.UI_CompareCards()
	local c = controls.compare
	if not c then return nil end
	local out = {}
	for _, b in ipairs(c.cards) do out[b.key] = b end
	return out
end

function Refresh()
	if not frame then return end
	syncControls()
	local list = pages.plan.scroll.child
	for _, r in ipairs(rows) do r:Hide() end
	if not plan then
		controls.listHead:Hide()
		if controls.ladder then controls.ladder:Hide() end
		if controls.compare then controls.compare:Hide(); if controls.compare.toggle then controls.compare.toggle:Hide() end end
		for _, r in ipairs(compareRows) do r:Hide() end
		pages.plan.empty:Show()
		list:SetHeight(1)
		frame.summary:SetText("")
		return
	end
	pages.plan.empty:Hide()
	local s = BP.Settings()
	local y, n, count = 0, 0, 0
	local ordered = plan.slots
	if plan.limited then
		ordered = {}
		for _, e in ipairs(plan.slots) do ordered[#ordered + 1] = e end
		table.sort(ordered, function(a, b)
			local oa, ob = a.order or 999, b.order or 999
			if oa ~= ob then return oa < ob end
			return false
		end)
	end
	y = ladderStrip(list, y)
	-- Every slot at each effort, instead of the plan's rows (the effort
	-- cards on top then; under the rows otherwise, the plan first).
	local grid = s.compareView and BP.TierTotals(plan) ~= nil
	if grid then y = compareStrip(list, y) end
	grid = grid and controls.compare and controls.compare:IsShown()
	controls.listHead:Hide()
	if grid then
		if setsBar then setsBar:Hide() end
		if controls.gearWarn then controls.gearWarn:Hide() end
		if controls.specWarn then controls.specWarn:Hide() end
		if controls.repHead then controls.repHead:Hide() end
		for _, l in ipairs(repLines) do l:Hide() end
		y = fillCompare(list, y)
		list:SetHeight(math.max(1, y))
		pages.plan.scroll:UpdateThumb()
		return
	end
	for _, r in ipairs(compareRows) do r:Hide() end
	y = setsLine(list, y)
	y = specLine(list, y)
	y = wrongGearLine(list, y)
	y = repStrip(list, y)
	controls.listHead:ClearAllPoints()
	controls.listHead:SetPoint("TOPLEFT", 0, -y); controls.listHead:SetPoint("TOPRIGHT", 0, -y)
	controls.listHead:Show()
	y = y + 26
	-- Every slot, always: one you have or one under Upgrade at least is
	-- dimmed, there to right-click back into the plan.
	for _, e in ipairs(ordered) do
		n = n + 1
		local r = rows[n] or makeRow(list, n)
		rows[n] = r
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", 0, -y)
		r:SetPoint("TOPRIGHT", 0, -y)
		r.stripe:SetShown(n % 2 == 0)
		fillRow(r, e)
		r:Show()
		y = y + ROW_H
		if e.pick and e.src and not e.have then count = count + 1 end
	end
	y = compareStrip(list, y + 14) -- the effort cards, under the plan
	list:SetHeight(math.max(1, y))
	pages.plan.scroll:UpdateThumb()
	local together, alone = plan.seconds or 0, plan.alone or 0
	local saved = (alone - together > 600) and string.format("  |c%s(%s one by one)|r", BP.Hex("textMuted"), BP.EffortText(alone)) or ""
	if plan.limited then
		local goldText = ""
		if plan.goldBudget then goldText = string.format("  ·  %dg of %dg", math.floor((plan.goldSpent or 0) / 10000 + 0.5), math.floor(plan.goldBudget / 10000)) end
		if plan.noGold then goldText = "  ·  no gold" end
		frame.summary:SetText(string.format("|c%s%s:|r %d picks  ·  %s  ·  +%.0f gain%s   |c%s%d picks in all, %s|r",
			BP.Hex("accent"), plan.session and "Tonight" or "Planned", plan.sessionCount or 0, BP.EffortText(plan.sessionSeconds or 0), plan.sessionValue or 0, goldText,
			BP.Hex("textMuted"), count, BP.EffortText(together)))
	else
		local cost = (plan.goldAll or 0) > 0 and ("  ·  " .. (BP.Money(plan.goldAll))) or (plan.noGold and "  ·  no gold" or "")
		frame.summary:SetText(string.format("%d picks to get  ·  %s in all%s%s", count, BP.EffortText(together), saved, cost) .. BP.RaidWeeksText(plan))
	end
	if pages.guide and pages.guide:IsShown() then renderGuide(pages.guide) end
end

-- Raid drops in the plan, in weeks: "  ·  2 raid drops over ~10 weeks", or "".
function BP.RaidWeeksText(p)
	local n, most = 0, 0
	for _, e in ipairs(p and p.slots or {}) do
		local w = e.pick and e.src and not e.have and not e.small and e.src.weeks
		if w and w > 1 then n = n + 1; if w > most then most = w end end
	end
	if n == 0 then return "" end
	return "  ·  |c" .. BP.Hex("warning") .. n .. (n == 1 and " raid drop" or " raid drops") .. " (luck)|r"
end

local rerun = false
function BP.RunOptimize()
	-- Asked while one runs (a quick swap back): run again once it ends, with the newest settings.
	if BP.IsOptimizing() then rerun = true return end
	-- Run before the window was ever opened (following FLBiS at login): no
	-- Optimize button or progress bar yet, so the plan runs without them.
	local ui = controls.go ~= nil
	if ui then controls.go:SetBusy(true, "Optimizing…") end
	-- The settings fold away again: the picks are what comes next.
	BP.Settings().planOpen = nil
	if plan and ui then syncControls() end
	if ui then
		controls.bar:Show()
		controls.barFill:SetWidth(1)
	end
	local st = BP.Settings()
	-- Two sets: plan each set in turn (the second's progress after the first's),
	-- then show the set you were on.
	local sets = st.specMode == "sets"
	local keep = st.activeSet or 1
	local results = {}
	local setNo = 1
	if sets then st.setB = st.setB or BP.DefaultSetB(); st.activeSet = 1 end
	local function progressFn(f, msg)
		if not ui then return end
		local frac = sets and ((setNo - 1) + f) / 2 or f
		controls.barFill:SetWidth(math.max(1, (controls.bar:GetWidth()) * frac))
		local names = sets and BP.SetNames()
		controls.status:SetText((sets and (names[setNo] .. " set: ") or "") .. (msg or ""))
	end
	local finish
	local function onSetDone(p, err)
		if sets then
			if p then results[setNo] = p end
			if setNo == 1 and p then
				setNo = 2
				st.activeSet = 2
				BP.Optimize(progressFn, onSetDone)
				return
			end
			st.activeSet = keep
			BP.SetPlans = (results[1] or results[2]) and results or BP.SetPlans
			pcall(BP.SaveSetPlans, BP.SetPlans)
			local shown = BP.SetPlans and (BP.SetPlans[keep] or BP.SetPlans[1])
			if shown then
				BP.LastPlan = shown
				pcall(BP.SavePlan, shown)
				BP.Fire("PLAN")
				p = shown
			end
		end
		finish(p, err)
	end
	finish = function(p, err)
		if ui then
			controls.go:SetBusy(false)
			controls.bar:Hide()
		end
		local l = BP.LastLog
		local done = l and string.format("Done in %.1f s", (l.totalMs or 0) / 1000) or ""
		if ui then controls.status:SetText(err and ("|c" .. BP.Hex("danger") .. err .. "|r") or done) end
		if p then plan = p end
		-- Optimize keeps you on the Plan tab, the new plan in front of you
		-- (Work through it moves on, when you choose).
		-- A route already built follows the new plan (Polestar would show the old one),
		-- once the last of quick swaps has run (each rebuild is a whole guide).
		if p and BP.Settings().route and not rerun then
			local ok, id, why = pcall(BP.BuildRoute, p)
			if ok and id then
				BP.Print("Route rebuilt for the new plan.")
			elseif ok and why == "Polestar could not build a guide for any pick." then
				-- Nothing in the new plan to route: the old route would mislead.
				BP.ClearRoute()
				BP.Print("The new plan has nothing to route, so the old route was closed.")
			end
		end
		Refresh()
		if rerun then rerun = false; BP.RunOptimize() end
	end
	BP.Optimize(progressFn, onSetDone)
end

---------------------------------------------------------------------------
-- Settings tab: how BiS Path behaves around the plan (the tracker, tooltips,
-- chat), grouped, each with a line saying what it does. The plan's own
-- choices stay on the Plan tab.
---------------------------------------------------------------------------

local function onOff(key)
	return function() return BP.Settings()[key] ~= false end,
		function(v) if v then BP.Settings()[key] = nil else BP.Settings()[key] = false end end
end

local FADE_TIP = "Faded, the tracker comes back while the mouse is over it."
-- A new look shows after a reload (windows are coloured as they're built): ask.
local function askReload()
	if not (StaticPopupDialogs and StaticPopup_Show and ReloadUI) then
		BP.Print("Your new look shows after a reload: type /reload.")
		return
	end
	StaticPopupDialogs.BISPATH_RELOAD = StaticPopupDialogs.BISPATH_RELOAD or {
		text = "BiS Path's new look shows after a reload. Reload now?",
		button1 = "Reload", button2 = "Later",
		OnAccept = function() ReloadUI() end,
		timeout = 0, whileDead = true, hideOnEscape = true,
	}
	StaticPopup_Show("BISPATH_RELOAD")
end
local function lookChoices()
	local out = {}
	for _, l in ipairs(BP.Looks()) do out[#out + 1] = { l.key, l.label } end
	return out
end
local function lookDesc()
	local bits = {}
	for _, l in ipairs(BP.Looks()) do bits[#bits + 1] = l.label .. ": " .. (l.desc:gsub("%.$", "")) end
	return table.concat(bits, ". ") .. ". Shows after a reload."
end
local SETTINGS = {
	{ head = "Look", sub = "BiS Path's colours and art: its own, whatever other add-ons change." },
	{ label = "Look", desc = lookDesc(), choices = lookChoices(),
		bind = { function() return BP.ChosenLook() end, function(v) BP.SetLook(v) end },
		after = function() if BP.ChosenLook() ~= BP.Look().key then askReload() end end },
	{ head = "Planning", sub = "What the plan aims for as you level." },
	{ label = "Plan for level 60 from", desc = "From this level, My level and +5 levels plan for 60: no gear you'd replace a level or two later. Pinning a set's piece plans for 60 too.",
		choices = { { 55, "55" }, { 57, "57" }, { 58, "58" }, { false, "Off" } }, default = 57,
		bind = { function() return BP.SixtyFrom() or false end,
			function(v) if v == 57 then BP.Settings().sixtyFrom = nil else BP.Settings().sixtyFrom = v end end },
		after = function() if BP.SyncControls then BP.SyncControls() end end },
	{ label = "Raid loot", desc = "How your raid shares its drops: yours whenever it drops (Mine), a roll, about 1 in 2 of those you want (Roll), or about 1 in 3 (DKP). It weighs raid picks against quicker gear in the plan.",
		choices = { { "mine", "Mine" }, { "roll", "Roll" }, { "dkp", "DKP" } }, default = "dkp",
		bind = { function() return BP.Settings().raidLoot or "dkp" end, function(v) BP.Settings().raidLoot = (v ~= "dkp") and v or nil end },
		after = function() if BP.ClearCache then BP.ClearCache() end end },
	{ head = "Tracker", sub = "The small window that walks you to your next pick." },
	{ label = "Upgrades where you are", desc = "The tracker's \"In <zone>\" list: quests here whose reward is an upgrade; inside a dungeon, what drops there.",
		choices = { { true, "On" }, { false, "Off" } }, bind = { onOff("zoneUpgrades") } },
	{ label = "Your other characters", desc = "Unbound upgrades your other characters (same realm and faction) hold for this one: mail them over.",
		choices = { { true, "On" }, { false, "Off" } }, bind = { onOff("altItems") }, after = function() if BP.Alts then BP.Alts.Clear() end end },
	{ head = "Tracker fading", sub = "How the tracker gets out of your way. " .. FADE_TIP },
	{ label = "Out of combat", desc = "Fade: faint until you point at it.",
		choices = { { "show", "Show" }, { "fade", "Fade" } },
		bind = { function() return BP.Settings().trackerIdle or "show" end, function(v) BP.Settings().trackerIdle = (v ~= "show") and v or nil end },
		after = function() if BP.Tracker and BP.Tracker.ApplyCombat then BP.Tracker.ApplyCombat() end end },
	{ label = "In combat", desc = "While you fight, anywhere. Hide: gone until the fight ends; your time still counts.",
		choices = { { "show", "Show" }, { "fade", "Fade" }, { "hide", "Hide" } },
		bind = { function() return BP.Settings().trackerCombat or "show" end, function(v) BP.Settings().trackerCombat = (v ~= "show") and v or nil end },
		after = function() if BP.Tracker and BP.Tracker.ApplyCombat then BP.Tracker.ApplyCombat() end end },
	{ label = "In raids", desc = "Inside a raid between pulls, where the tracker lists what drops there. In a fight, In combat decides.",
		choices = { { "show", "Show" }, { "fade", "Fade" }, { "hide", "Hide" } },
		bind = { function() return BP.Settings().trackerRaid or "show" end, function(v) BP.Settings().trackerRaid = (v ~= "show") and v or nil end },
		after = function() if BP.Tracker and BP.Tracker.ApplyCombat then BP.Tracker.ApplyCombat() end end },
	{ label = "Faded to", desc = "How much of the tracker shows while faded.",
		choices = { { 0.15, "15%" }, { 0.3, "30%" }, { 0.5, "50%" } }, default = 0.3,
		bind = { function() return BP.Settings().trackerFadeAlpha or 0.3 end, function(v) BP.Settings().trackerFadeAlpha = (v ~= 0.3) and v or nil end },
		after = function() if BP.Tracker and BP.Tracker.ApplyCombat then BP.Tracker.ApplyCombat() end end },
	{ head = "Discovery", sub = "How much the plan gives away before you find it." },
	{ label = "How much to show", desc = "Full: the item, the quest, the boss. Hints: only that an upgrade waits, and for which slot; you find it. On the tracker and in chat.",
		choices = { { "full", "Full" }, { "hints", "Hints" } },
		bind = { function() return BP.Settings().discoverHints == "hints" and "hints" or "full" end, function(v) BP.Settings().discoverHints = v end } },
	{ head = "Tooltips and rolls", sub = "Notes BiS Path adds to the game's own windows." },
	{ label = "Quest givers", desc = "A quest giver's tooltip names the upgrade it starts.", choices = { { true, "On" }, { false, "Off" } }, bind = { onOff("giverTips") } },
	{ label = "Loot rolls", desc = "A line over a Need/Greed roll: one of your picks, or how much of an upgrade it is.", choices = { { true, "On" }, { false, "Off" } }, bind = { onOff("rollTips") } },
	{ label = "Don't sell", desc = "Picks and their reagents say so on their tooltips; a vendor names any you carry, and selling one offers the buyback.",
		choices = { { true, "On" }, { false, "Off" } }, bind = { onOff("keepWarn") } },
	{ label = "Auction House", desc = "A window beside the Auction House: Find upgrades lists what's for sale now that is an upgrade for you, by upgrade, price or upgrade per gold. Button: a BiS Path button by the Auction House opens it. Opens itself: it opens with the Auction House.",
		choices = { { "button", "Button" }, { "auto", "Opens itself" }, { false, "Off" } },
		bind = { function()
			local v = BP.Settings().ahPanel
			if v == false then return false end
			return v == "auto" and "auto" or "button"
		end,
			function(v) BP.Settings().ahPanel = (v == "button") and nil or v end } },
	{ head = "Chat", sub = "What BiS Path says in your chat window." },
	{ label = "Notes in chat", desc = "All: zones, dungeons, new levels, picks you got, your other characters. Important: only a changed plan, a last chance, reagents ready and don't sell. Off: only what you ask for.",
		choices = { { "all", "All" }, { "important", "Important" }, { "off", "Off" } },
		bind = { function() return BP.ChatLevel() end, function(v) local st = BP.Settings(); st.chatLevel = (v ~= "all") and v or nil; st.discoverChat = nil end } },
	{ head = "Your pace", sub = "Time estimates learn from how long your picks take." },
	{ label = "Timed picks", desc = "Estimates follow how long your picks really took. Forget them to go back to Polestar's.",
		button = { "Forget my pace", function() BP.ForgetPace() end } },
	{ head = "Window and data", sub = "Positions, caches and starting over." },
	{ label = "Key bindings", desc = "Open BiS Path, show the tracker, Guide me: Game Menu, Key Bindings, BiS Path." },
	{ label = "Window", desc = "Put the window and the tracker back where they start.", button = { "Reset position", function() BP.ResetUI() end } },
	{ label = "Caches", desc = "Read the items, quests and sources again on the next Optimize.", button = { "Clear caches", function() BP.ClearCache(); BP.Print("Caches cleared.") end } },
	{ label = "Everything", desc = "Every setting back to its default, pins and skips too, and the plan cleared.", button = { "Reset everything", function() BP.ResetSettings(true) end }, danger = true },
}
BP.SETTINGS = SETTINGS -- for tests

-- Each section is a card: a title and a line saying what it covers, then its
-- rows, split by hairlines. A row: the setting and what it does on the left,
-- its choice (joined pills) or button on the right. Built once; laid out again
-- whenever the page's width changes, since wrapped text sets every height.
local CARD_PAD, ROW_PAD, CARD_GAP = 16, 12, 12

function buildSettings(page)
	page.scroll = scrollArea(page)
	page.scroll:SetPoint("TOPLEFT", PAD, -PAD)
	page.scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	local body = page.scroll.child
	local syncs, cards = {}, {}
	local card

	for _, def in ipairs(SETTINGS) do
		if def.head then
			card = CreateFrame("Frame", nil, body)
			card.rows = {}
			local bg = tex(card, "BACKGROUND", "panel")
			bg:SetAllPoints()
			BP.Border(card, 1, 1, 1, 0.08)
			card.stripe = tex(card, "ARTWORK", "accent", 0.9)
			card.stripe:SetSize(3, 14)
			card.stripe:SetPoint("TOPLEFT", CARD_PAD - 8, -CARD_PAD)
			card.head = text(card, "heading", "text")
			card.head:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
			card.head:SetText(def.head)
			if def.sub then
				card.sub = text(card, "small", "textMuted")
				card.sub:SetWordWrap(true)
				card.sub:SetText(def.sub)
			end
			cards[#cards + 1] = card
		elseif card then
			local row = { ctrlW = 0 }
			if #card.rows > 0 then row.line = tex(card, "ARTWORK", "text", 0.07); row.line:SetHeight(1) end
			if def.choices then
				local pills, prev = {}, nil
				for i = #def.choices, 1, -1 do
					local c = def.choices[i]
					local b = pill(card, c[2], function()
						def.bind[2](c[1])
						if def.after then def.after() end
						if BP.Tracker and BP.Tracker.Refresh then pcall(BP.Tracker.Refresh) end
						for _, f in ipairs(syncs) do f() end
					end)
					b:SetWidth(math.max(52, b:GetWidth()))
					-- Joined: each pill overlaps its neighbour's hairline.
					if prev then b:SetPoint("RIGHT", prev, "LEFT", 1, 0) else row.ctrl = b end
					row.ctrlW = row.ctrlW + b:GetWidth() - 1
					pills[c[1]] = b
					prev = b
				end
				syncs[#syncs + 1] = function()
					local v = def.bind[1]()
					for val, b in pairs(pills) do b:SetOn(val == v) end
				end
			elseif def.button then
				row.ctrl = pill(card, def.button[1], def.button[2])
				if def.danger then row.ctrl.label:SetTextColor(BP.Color("danger")) end
				row.ctrlW = row.ctrl:GetWidth()
			end
			row.label = text(card, "label", "text")
			row.label:SetText(def.label)
			row.desc = text(card, "small", "textMuted")
			row.desc:SetWordWrap(true)
			row.desc:SetText(def.desc or "")
			card.rows[#card.rows + 1] = row
		end
	end

	local lastW
	local function layout()
		local w = math.floor(body:GetWidth() or 0)
		if w < 100 or w == lastW then return end
		lastW = w
		local cardW = w - 10 -- room for the scroll thumb
		local inner = cardW - 2 * CARD_PAD
		local y = 0
		for _, c in ipairs(cards) do
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -y)
			c:SetWidth(cardW)
			local cy = CARD_PAD + 18
			if c.sub then
				c.sub:ClearAllPoints()
				c.sub:SetPoint("TOPLEFT", CARD_PAD, -cy)
				c.sub:SetWidth(inner)
				cy = cy + math.max(14, c.sub:GetStringHeight())
			end
			cy = cy + ROW_PAD + 4
			for i, r in ipairs(c.rows) do
				if r.line then
					r.line:ClearAllPoints()
					r.line:SetPoint("TOPLEFT", CARD_PAD, -cy)
					r.line:SetWidth(inner)
					cy = cy + ROW_PAD
				end
				if r.ctrl then r.ctrl:ClearAllPoints(); r.ctrl:SetPoint("TOPRIGHT", c, "TOPRIGHT", -CARD_PAD, -cy) end
				r.label:ClearAllPoints()
				r.label:SetPoint("TOPLEFT", CARD_PAD, -cy)
				r.desc:ClearAllPoints()
				r.desc:SetPoint("TOPLEFT", CARD_PAD, -cy - 18)
				r.desc:SetWidth(math.max(120, inner - r.ctrlW - 24))
				cy = cy + math.max(24, 18 + math.max(14, r.desc:GetStringHeight()))
				if i < #c.rows then cy = cy + ROW_PAD end
			end
			cy = cy + CARD_PAD
			c:SetHeight(cy)
			y = y + cy + CARD_GAP
		end
		body:SetHeight(math.max(1, y - CARD_GAP))
		page.scroll:UpdateThumb()
	end
	if body.HookScript then body:HookScript("OnSizeChanged", function() layout() end) end
	page.layout = function() lastW = nil; layout() end
	page.sync = function() for _, f in ipairs(syncs) do f() end; page.layout() end
	page.sync()
end

local function build()
	frame = CreateFrame("Frame", "BiSPathFrame", UIParent)
	local saved = BP.Account().window
	frame:SetSize(saved.w or W, saved.h or H)
	-- Resizable: wider or taller from the corner grip (not smaller than the controls need).
	BP.MakeResizable(frame, W, 560, 1400, 1400, function(w, h)
		local win = BP.Account().window
		win.w, win.h = math.floor(w + 0.5), math.floor(h + 0.5)
	end)
	frame:SetScript("OnSizeChanged", function()
		-- (sized while the window is still being built: the pages come later)
		if pages.guide and pages.guide.scroll and pages.guide:IsShown() then renderGuide(pages.guide) end
		if pages.plan and pages.plan.scroll then pages.plan.scroll:UpdateThumb() end
		if controls.body and controls.body:IsShown() then layoutCard() end
	end)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	local pos = BP.Account().window
	if pos.point then frame:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0) else frame:SetPoint("CENTER") end
	tinsert(UISpecialFrames, "BiSPathFrame")

	-- Solid: the theme's ground is see-through, and the world and the quest
	-- tracker behind showed through the rows.
	BP.Shell(frame) -- (after OnSizeChanged is set: the Daylight shell hooks it)

	-- Header band.
	local header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT"); header:SetPoint("TOPRIGHT"); header:SetHeight(64)
	local band = tex(header, "BACKGROUND", "sidebar")
	band:SetAllPoints()
	local glow = header:CreateTexture(nil, "BORDER")
	glow:SetAllPoints()
	glow:SetColorTexture(1, 1, 1, 1)
	local ar, ag, ab = BP.Color("accent")
	if glow.SetGradient and CreateColor then
		glow:SetGradient("VERTICAL", CreateColor(ar, ag, ab, 0), CreateColor(ar, ag, ab, 0.10))
	else
		glow:SetColorTexture(ar, ag, ab, 0.05)
	end
	header:EnableMouse(true)
	header:RegisterForDrag("LeftButton")
	header:SetScript("OnDragStart", function() frame:StartMoving() end)
	header:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		local p, _, rel, x, y = frame:GetPoint()
		local w = BP.Account().window
		w.point, w.rel, w.x, w.y = p, rel, x, y
	end)
	-- The window's menu: from the menu button, or a right-click on the header.
	local function windowMenu()
		-- Actions only: the switches live on the Settings tab.
		showMenu(nil, {
			{ text = "BiS Path", header = true },
			{ text = "Settings", func = function() selectTab("settings") end },
			{ text = "Show or hide the tracker", func = function() if BP.Tracker then BP.Tracker.Toggle() end end },
			{ text = "Reset window position", func = function() BP.ResetUI() end },
			{ text = "Clear the plan", func = function() BP.ClearPlan() end },
			{ text = "Show the last run's log", func = function() BP.PrintLog() end },
			{ text = "Clear caches", func = function() BP.ClearCache(); BP.Print("Caches cleared.") end },
			{ text = "Reset everything (settings and plan)", color = "danger", func = function() BP.ResetSettings(true) end },
		})
	end
	header:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then windowMenu() end
	end)
	local star = header:CreateTexture(nil, "ARTWORK")
	star:SetSize(22, 22)
	star:SetPoint("TOPLEFT", PAD, -14)
	star:SetTexture(MEDIA .. "star")
	star:SetVertexColor(BP.Color("accent"))
	local title = text(header, "title", "text")
	title:SetPoint("LEFT", star, "RIGHT", 8, 0)
	title:SetText("BiS Path")
	frame.subtitle = text(header, "small", "textMuted")
	frame.subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	frame.subtitle:SetWordWrap(false)
	-- The path meter: your plan's slots done, a bar; its tooltip, this session.
	local meter = CreateFrame("Button", nil, header)
	meter:SetSize(150, 16)
	meter:SetPoint("TOPRIGHT", header, "TOPRIGHT", -16, -40)
	meter.label = text(meter, "small", "textMuted", "RIGHT")
	meter.label:SetPoint("RIGHT", 0, 0)
	meter.bar = progressBar(meter, 5)
	meter.bar.track:SetPoint("RIGHT", meter.label, "LEFT", -8, 0)
	meter.bar.track:SetWidth(70)
	meter:SetScript("OnClick", function() selectTab("bis") end)
	meter:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		local J = BP.Journey
		local done, total = 0, 0
		if J then done, total = J.PathDone() end
		GameTooltip:AddLine("Your path: " .. done .. " of " .. total .. " slots done")
		GameTooltip:AddLine("A slot is done when you wear your plan's pick, or nothing your settings allow beats what you have.", 0.7, 0.7, 0.7, true)
		local lines, mins = {}, 0
		if J then lines, mins = J.Recap() end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("This session" .. (mins > 0 and (" (" .. mins .. " min)") or ""), BP.Color("accent"))
		if #lines == 0 then GameTooltip:AddLine("Nothing new yet.", 0.6, 0.6, 0.6) end
		for _, l in ipairs(lines) do GameTooltip:AddLine(l, 0.9, 0.9, 0.9) end
		GameTooltip:AddLine("Click: the Gear tab.  /bpath recap: this in chat.", 0.5, 0.5, 0.5, true)
		GameTooltip:Show()
	end)
	meter:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.meter = meter
	-- Your plan's spec against FLBiS's, when they differ (BP.SpecSync): amber,
	-- and a click says what to do.
	local sync = CreateFrame("Button", nil, header)
	sync:SetHeight(18)
	sync:SetPoint("RIGHT", meter, "LEFT", -14, 0)
	sync.bg = tex(sync, "BACKGROUND", "warning", 0.14); sync.bg:SetAllPoints()
	sync.label = text(sync, "caption", "warning", "CENTER"); sync.label:SetPoint("CENTER")
	sync:SetScript("OnClick", function() BP.SpecSyncMenu() end)
	sync:SetScript("OnEnter", function(self)
		local st = BP.SpecSync()
		if not st then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Plan: " .. BP.SpecLabel(st.want) .. "   ·   FLBiS: " .. BP.SpecLabel(st.flb))
		if st.stale then
			GameTooltip:AddLine("The plan on show was made for " .. BP.SpecLabel(BP.LastPlan.spec) .. ". Optimize to plan for " .. BP.SpecLabel(st.want) .. ".", 1, 0.8, 0.3, true)
		end
		if not st.exact then
			GameTooltip:AddLine("Forever Leveling BiS scores items exactly only for its own spec and spec lines. For " .. BP.SpecLabel(st.want)
				.. " BiS Path scores by FLBiS's weights over each item's stats: close, but no set bonuses or special effects.", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:AddLine("Click: what to do", BP.Color("accent"))
		GameTooltip:Show()
	end)
	sync:SetScript("OnLeave", function() GameTooltip:Hide() end)
	sync:Hide()
	frame.sync = sync
	frame.subtitle:SetPoint("RIGHT", sync, "LEFT", -12, 0)
	local close = CreateFrame("Button", nil, header)
	close:SetSize(24, 24)
	close:SetPoint("TOPRIGHT", -10, -10)
	close.x = close:CreateTexture(nil, "ARTWORK")
	close.x:SetSize(14, 14)
	close.x:SetPoint("CENTER")
	close.x:SetTexture(MEDIA .. "close")
	close.x:SetVertexColor(BP.Color("textMuted"))
	close:SetScript("OnEnter", function(self) self.x:SetVertexColor(BP.Color("text")) end)
	close:SetScript("OnLeave", function(self) self.x:SetVertexColor(BP.Color("textMuted")) end)
	close:SetScript("OnClick", function() frame:Hide() end)
	local menuBtn = CreateFrame("Button", nil, header)
	menuBtn:SetSize(24, 24)
	menuBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
	menuBtn.icon = menuBtn:CreateTexture(nil, "ARTWORK")
	menuBtn.icon:SetSize(14, 14)
	menuBtn.icon:SetPoint("CENTER")
	menuBtn.icon:SetTexture(MEDIA .. "menu")
	menuBtn.icon:SetVertexColor(BP.Color("textMuted"))
	menuBtn:SetScript("OnEnter", function(self)
		self.icon:SetVertexColor(BP.Color("text"))
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Menu: reset the window or settings, caches, log")
		GameTooltip:Show()
	end)
	menuBtn:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textMuted")); GameTooltip:Hide() end)
	menuBtn:SetScript("OnClick", function() windowMenu() end)
	frame.menuBtn = menuBtn
	local hair = tex(header, "ARTWORK", "text", 0.08)
	hair:SetPoint("BOTTOMLEFT"); hair:SetPoint("BOTTOMRIGHT"); hair:SetHeight(1)

	-- Tabs on the header's foot.
	-- The tabs read as the way you use it: Plan (set up and Optimize), then
	-- what you do with the plan: Checklist, Quests, Dungeons, BiS, each with
	-- its count. Settings sits at the right.
	local TAB_DEFS = { { "plan", "Plan" }, { "guide", "Checklist" }, { "quests", "Quests" }, { "dungeons", "Dungeons" }, { "raids", "Raids" }, { "sets", "Sets" }, { "bis", "Gear" }, { "settings", "Settings" } }
	local TAB_TIP = {
		plan = { "1  Plan", "Set up: your spec, the level and gear you plan for, effort, gold and content. Optimize, then work through it in the next tabs." },
		guide = { "2  Checklist", "What the plan takes: quests to have before your runs, what to buy, reputation, professions, groups, and each pick." },
		quests = { "2  Quests", "Quests whose rewards beat what you wear: by where their next step is, with what to pick up before a dungeon." },
		dungeons = { "2  Dungeons", "The dungeons your plan runs: your picks from each, then the other upgrades." },
		raids = { "2  Raids", "Forever's raids, boss by boss: the drops that are upgrades for you, your BiS badged." },
		sets = { "2  Sets", "Dungeon, Tier 0.5 and raid sets for your class: what you have, where each piece drops, and the Tier 0.5 upgrade path." },
		bis = { "2  Gear", "What you wear in each slot, your plan's pick and the slot's best. Slots framed in gold when you have the best, blue when a lower-rank piece is in your bags or bank." },
	}
	for _, def in ipairs(TAB_DEFS) do
		local t = CreateFrame("Button", nil, header)
		t:SetHeight(22)
		t.label = text(t, "label", "textMuted", "CENTER")
		t.label:SetPoint("CENTER")
		t.label:SetText(def[2])
		t.name = def[2]
		t.line = tex(t, "ARTWORK", "accent")
		t.line:SetPoint("BOTTOMLEFT"); t.line:SetPoint("BOTTOMRIGHT"); t.line:SetHeight(2)
		t:SetScript("OnClick", function() selectTab(def[1]) end)
		local tip = TAB_TIP[def[1]]
		if tip then
			t:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
				GameTooltip:AddLine(tip[1]); GameTooltip:AddLine(tip[2], 0.7, 0.7, 0.7, true)
				GameTooltip:Show()
			end)
			t:SetScript("OnLeave", function() GameTooltip:Hide() end)
		end
		tabs[def[1]] = t
		if JOURNAL_VIEW[def[1]] and def[1] ~= "dungeons" then
			pages[def[1]] = pages.dungeons -- (the journal's page, another view)
		else
			local page = CreateFrame("Frame", nil, frame)
			page:SetPoint("TOPLEFT", 0, -64)
			page:SetPoint("BOTTOMRIGHT", 0, 0)
			pages[def[1]] = page
		end
	end
	-- Plan › then the rest: the step from setting up to doing.
	frame.flow = text(header, "label", "textMuted", "CENTER")
	frame.flow:SetText(BP.InlineIcon("chevron-right", 10, "textMuted"))
	layoutTabs()
	-- Tabs sit over the header's lower edge: lift the title block a little.
	header:SetHeight(84)
	pages.plan:SetPoint("TOPLEFT", 0, -84)
	pages.guide:SetPoint("TOPLEFT", 0, -84)
	pages.settings:SetPoint("TOPLEFT", 0, -84)
	pages.dungeons:SetPoint("TOPLEFT", 0, -84)
	if BP.Journal then BP.Journal.Build(pages.dungeons) end
	pages.quests:SetPoint("TOPLEFT", 0, -84)
	if BP.QuestsView then BP.QuestsView.Build(pages.quests) end
	pages.bis:SetPoint("TOPLEFT", 0, -84)
	if BP.BisView then BP.BisView.Build(pages.bis) end

	-----------------------------------------------------------------------
	-- Plan page: controls card
	local p = pages.plan
	local card = CreateFrame("Frame", nil, p)
	card:SetPoint("TOPLEFT", PAD, -PAD)
	card:SetPoint("TOPRIGHT", -PAD, -PAD)
	card:SetHeight(234)
	local cbg = tex(card, "BACKGROUND", "panel")
	cbg:SetAllPoints()
	BP.Border(card, 1, 1, 1, 0.08)
	-- The settings themselves: folded away to one summary line once there is a
	-- plan (controls.fold), so the picks get the room.
	local body = CreateFrame("Frame", nil, card)
	body:SetAllPoints()
	controls.body = body

	local s = BP.Settings()
	local LABEL_X, CTRL_X = 14, 130

	local c1 = caption(body, "Target level")
	c1:SetPoint("TOPLEFT", LABEL_X, -18)
	local minus = pill(body, "-", function() BP.SetTargetLevel(BP.TargetLevel() - 1); syncControls() end, 26)
	minus:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -22)
	controls.level = text(body, "title", "text", "CENTER")
	controls.level:SetWidth(36)
	controls.level:SetPoint("LEFT", minus, "RIGHT", 4, 0)
	local plus = pill(body, "+", function() BP.SetTargetLevel(BP.TargetLevel() + 1); syncControls() end, 26)
	plus:SetPoint("LEFT", controls.level, "RIGHT", 4, 0)
	-- The presets: My level, +5 levels, Pre-raid 60, Raid BiS 60.
	controls.levelPlus = plus
	controls.minus = minus
	controls.targets = {}
	local prevT = plus
	for _, t in ipairs(BP.TARGETS) do
		local b = pill(body, t.label, function(self)
			if self.inactive then return end
			BP.SetTarget(t.key); syncControls()
		end)
		b:SetPoint("LEFT", prevT, "RIGHT", prevT == plus and 12 or 6, 0)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine(t.label)
			if self.inactive then
				GameTooltip:AddLine(self.inactive, 1, 0.82, 0.4, true)
			else
				GameTooltip:AddLine(t.tip, 1, 1, 1, true)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide() end)
		controls.targets[t.key] = b
		prevT = b
	end
	-- Spec: its own row. One pill per spec, then Hybrid and Two sets: built in syncControls.
	local c6 = caption(body, "Spec")
	c6:SetPoint("TOPLEFT", LABEL_X, -56)
	local specAnchor = CreateFrame("Frame", nil, body)
	specAnchor:SetSize(1, 1)
	specAnchor:SetPoint("LEFT", card, "TOPLEFT", CTRL_X - 11, -60)
	controls.specAnchor = specAnchor
	controls.card = card
	controls.specPills = {}
	controls.specHybrid = pill(body, "Hybrid", function() s.specMode = "both"; syncControls() end, 60)
	controls.specHybrid:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Hybrid: one set")
		GameTooltip:AddLine("Items good for all your Forever Leveling BiS spec lines at once: a compromise you wear in every role.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	controls.specHybrid:SetScript("OnLeave", function() GameTooltip:Hide() end)
	controls.specSets = pill(body, "Two sets", function()
		s.specMode = "sets"
		s.setB = s.setB or BP.DefaultSetB()
		syncControls()
	end, 76)
	controls.specSets:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine("Two sets")
		GameTooltip:AddLine("A plan for each of two specs (your main and another), to carry both and swap: each slot's pick for each set, with the items both share marked.", 1, 1, 1, true)
		GameTooltip:AddLine("Optimize plans both. Switch sets above the picks.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	controls.specSets:SetScript("OnLeave", function() GameTooltip:Hide() end)

	-- Weapons: FLBiS's Weapons box, or one of the class's setups.
	local cW = caption(body, "Weapons")
	controls.weapons = {}
	do
		local _, classFile = UnitClass("player")
		local keys = { "flbis" }
		for _, k in ipairs(BP.WeaponChoices(classFile)) do keys[#keys + 1] = k end
		controls.weaponKeys = keys
		for _, k in ipairs(#keys > 2 and keys or {}) do
			local label = k == "flbis" and "As FLBiS" or (BP.SETUP_LABEL[k] or k)
			local b = pill(body, label, function() s.weaponSetup = (k ~= "flbis") and k or nil; syncControls() end)
			b.tooltip = function(tt)
				if k == "flbis" then
					local FLB = BP.FLB()
					local cur
					if FLB and FLB.GetSpec then cur = select(2, FLB.GetSpec()) end
					tt:AddLine("Weapons as Forever Leveling BiS has them")
					tt:AddLine("The setup in FLBiS's Weapons box" .. (cur and (": " .. (BP.SETUP_LABEL[cur] or cur)) or "") .. ".", 0.7, 0.7, 0.7, true)
				else
					tt:AddLine("Plan for: " .. label)
					tt:AddLine(k == "twohand" and "A two-handed weapon in your main hand, nothing in the off hand."
						or k == "held" and "A one-handed weapon and an off-hand item (held in off-hand)."
						or k == "shield" and "A one-handed weapon and a shield."
						or "A one-handed weapon in each hand.", 0.7, 0.7, 0.7, true)
					tt:AddLine("A spec that can't use it keeps FLBiS's setup. Optimize to use it.", 0.5, 0.5, 0.5, true)
				end
			end
			controls.weapons[k] = b
		end
		if #keys <= 2 then cW:Hide() end
	end

	local c2 = caption(body, "Effort")
	c2:SetPoint("TOPLEFT", LABEL_X, -94)
	controls.effort = {}
	local prev
	for _, e in ipairs(BP.EFFORTS) do
		local b = pill(body, BP.EFFORT_LABEL[e], function() BP.ApplyEffort(e); syncControls() end, 74)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -98) end
		b.tooltip = function(tt)
			local preset = BP.EFFORT_PRESETS[e] or {}
			local orderName = ({ value = "best value", fastest = "fastest first", impact = "biggest gain first" })[preset.order] or "best value"
			tt:AddLine(BP.EFFORT_LABEL[e] .. " effort")
			tt:AddLine("Also sets, under More options: " .. orderName .. ", and "
				.. (((preset.minUpgrade or 0) > 0) and ("upgrades of " .. preset.minUpgrade .. "% or more") or "any upgrade")
				.. ". Change them there if you like; they hold until you click an effort again.", 0.7, 0.7, 0.7, true)
			tt:AddLine("Slots you set by hand (click a pick's effort) keep their own.", 0.7, 0.7, 0.7, true)
		end
		controls.effort[e] = b
		prev = b
	end
	-- What the effort means, beside its caption.
	controls.effortHint = text(body, "caption", "textMuted")
	controls.effortHint:SetPoint("LEFT", c2, "RIGHT", 8, 0)

	local c3 = caption(body, "Spend time in")
	c3:SetPoint("TOPLEFT", LABEL_X, -132)
	controls.content = {}
	prev = nil
	for _, c in ipairs(BP.CONTENT) do
		local b = pill(body, c.label, function() s.content[c.key] = not s.content[c.key]; syncControls() end)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -136) end
		controls.content[c.key] = b
		if c.tip then b.tooltip = function(tt) tt:AddLine(c.label); tt:AddLine(c.tip, 0.7, 0.7, 0.7, true) end end
		prev = b
	end
	controls.content.faire.tooltip = function(tt)
		tt:AddLine("Darkmoon Faire")
		local here = BP.FaireActive()
		if here == true then tt:AddLine("The Faire is in town this week (the game's calendar).", 0.42, 0.85, 0.6, true)
		elseif here == false then tt:AddLine("The Faire is not in town this week (the game's calendar).", 0.98, 0.75, 0.3, true)
		else tt:AddLine("Turn it on when the Faire is in town: its vendors are only there that week.", 1, 1, 1, true) end
		tt:AddLine("Prizes bought with tickets count about 2 hours of turn-ins each.", 0.7, 0.7, 0.7, true)
	end
	controls.content.auction.tooltip = function(tt)
		tt:AddLine("Auction House")
		tt:AddLine("Bind-on-equip gear you can buy: a raid's or a world drop's BoE as well as crafted gear, at the price Polestar or Auctionator last saw.", 1, 1, 1, true)
		tt:AddLine("Only items seen there count: browse or scan the Auction House, then Optimize again. Costs gold, so set a gold budget other than None.", 0.7, 0.7, 0.7, true)
	end
	controls.content.pvp.tooltip = function(tt)
		local rank, name, progress = BP.PvPRank()
		tt:AddLine("PvP rank gear")
		if rank > 0 then
			tt:AddLine(string.format("You: %s (rank %d), %d%% to the next", name or "?", rank, math.floor((progress or 0) * 100 + 0.5)), 1, 1, 1)
		else
			tt:AddLine("You: no PvP rank yet", 1, 1, 1)
		end
		tt:AddLine("Gear you already have the rank for costs only the trip to the vendor. A higher rank is its rank points from where you stand, at about " .. BP.RANK_POINTS_PER_HOUR .. " an hour of battlegrounds (estimated), climbed once for every pick that needs it. Each week of the season opens more ranks: rank 14 from week 10. Honor gear (the Premier sets) costs honor and battleground marks; Premier weapons need rank 14 too.", 0.7, 0.7, 0.7, true)
	end

	-- More options: a toggle, and a line saying what is set while they are folded.
	controls.more = CreateFrame("Button", nil, body)
	controls.more:SetHeight(22)
	controls.more:SetPoint("LEFT", card, "TOPLEFT", LABEL_X - 2, -174)
	controls.more.label = text(controls.more, "label", "accent")
	controls.more.label:SetPoint("LEFT", 2, 0)
	controls.more:SetScript("OnClick", function() s.showMore = not s.showMore; syncControls() end)
	controls.moreSummary = text(body, "small", "textMuted")
	controls.moreSummary:SetPoint("LEFT", controls.more, "RIGHT", 12, 0)
	controls.advanced = {}

	local c9 = caption(body, "Order")
	c9:SetPoint("TOPLEFT", LABEL_X, -246)
	controls.advanced[#controls.advanced + 1] = c9
	controls.order = {}
	local prevO
	for _, o in ipairs({ { "value", "Best value", "Most gain per hour: the default. A big upgrade can come first even if it takes a while." },
		{ "fastest", "Fastest", "The quickest picks first, counting the trip from where you are: upgrades early and often." },
		{ "impact", "Biggest gain", "The largest upgrades first, however long they take." } }) do
		local b = pill(body, o[2], function() s.order = o[1]; syncControls() end)
		if prevO then b:SetPoint("LEFT", prevO, "RIGHT", 6, 0) else b:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -250) end
		b.tooltip = function(tt) tt:AddLine("Order: " .. o[2]); tt:AddLine(o[3], 0.7, 0.7, 0.7, true) end
		controls.order[o[1]] = b
		controls.advanced[#controls.advanced + 1] = b
		prevO = b
	end

	local c10 = caption(body, "Upgrade at least")
	c10:SetPoint("TOPLEFT", LABEL_X, -284)
	controls.advanced[#controls.advanced + 1] = c10
	controls.minUp = {}
	local prevM
	for _, pctv in ipairs({ 0, 5, 10, 20 }) do
		local b = pill(body, pctv == 0 and "Any" or ("+" .. pctv .. "%"), function() s.minUpgrade = pctv; syncControls() end, pctv == 0 and 44 or 52)
		if prevM then b:SetPoint("LEFT", prevM, "RIGHT", 6, 0) else b:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -288) end
		b.tooltip = function(tt)
			tt:AddLine(pctv == 0 and "Any upgrade" or ("Upgrades of " .. pctv .. "% or more"))
			tt:AddLine("How much better than what you wear, as Polestar shows it (\"+23%\"). Smaller ones are left out of the route and the tracker, folded into a line at the foot of the list. Items you starred or pinned always count.", 0.7, 0.7, 0.7, true)
		end
		controls.minUp[pctv] = b
		controls.advanced[#controls.advanced + 1] = b
		prevM = b
	end

	local c4 = caption(body, "Preferences")
	c4:SetPoint("TOPLEFT", LABEL_X, -322)
	controls.wish = pill(body, "Use FLBiS wish lists", function() s.useWishLists = not s.useWishLists; syncControls() end)
	controls.wish:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -326)
	for _, w in ipairs({ c4, controls.wish }) do controls.advanced[#controls.advanced + 1] = w end

	local c5 = caption(body, "Time tonight")
	c5:SetPoint("TOPLEFT", LABEL_X, -208)
	controls.advanced[#controls.advanced + 1] = c5
	controls.session = {}
	prev = nil
	for _, h in ipairs({ 0, 1, 2, 4 }) do
		local b = pill(body, h == 0 and "Any" or (h .. " h"), function() s.session = (h > 0) and h or nil; syncControls() end, h == 0 and 44 or 40)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", card, "TOPLEFT", CTRL_X, -212) end
		controls.session[h] = b
		controls.advanced[#controls.advanced + 1] = b
		prev = b
	end
	local c7 = caption(body, "Gold")
	c7:SetPoint("LEFT", prev, "RIGHT", 22, 0)
	controls.advanced[#controls.advanced + 1] = c7
	controls.gold = {}
	prev = nil -- the first gold pill sits after the caption
	for _, g in ipairs({ 0, 100, 300, -1 }) do
		local label = (g == 0 and "None") or (g < 0 and "Any") or (g .. "g")
		local b = pill(body, label, function() s.goldBudget = (g >= 0) and g or nil; syncControls() end, 50)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("LEFT", c7, "RIGHT", 10, 0) end
		controls.advanced[#controls.advanced + 1] = b
		b.tooltip = function(tt)
			tt:AddLine("Gold to spend on the plan")
			if g == 0 then tt:AddLine("Only sources that cost no gold: quests, drops, your own crafts with gathered materials.", 0.7, 0.7, 0.7, true)
			elseif g < 0 then tt:AddLine("No limit: prices are shown, nothing is left out for them.", 0.7, 0.7, 0.7, true)
			else tt:AddLine("Picks that would take the plan over " .. g .. "g wait for another day.", 0.7, 0.7, 0.7, true) end
		end
		controls.gold[g] = b
		prev = b
	end

	controls.ilvl = pill(body, "Prefer higher item level", function() s.preferIlvl = not s.preferIlvl; syncControls() end)
	controls.ilvl:SetPoint("LEFT", controls.wish, "RIGHT", 6, 0)
	controls.advanced[#controls.advanced + 1] = controls.ilvl
	controls.caps = { target = c1, spec = c6, weapons = cW, effort = c2, content = c3, order = c9, minUp = c10, prefs = c4, session = c5, gold = c7 }
	controls.ilvl.tooltip = function(tt)
		tt:AddLine("Prefer higher item level")
		tt:AddLine("Picks go by Forever Leveling BiS's score for your spec. With this on, when two items are within 2% of each other, the one with the higher item level wins (a little more armour, longer useful).", 0.7, 0.7, 0.7, true)
	end

	controls.specHybrid.tooltip = function(tt)
		tt:AddLine("Hybrid: good for every spec")
		if #BP.SpecLines() > 1 then
			tt:AddLine("Scores each of your Forever Leveling BiS spec lines and prefers the piece that is best across all of them.", 0.7, 0.7, 0.7, true)
		else
			tt:AddLine("Set up your other spec in Forever Leveling BiS (Settings, spec lines) to plan for both.", 0.98, 0.75, 0.3, true)
		end
	end

	-- Optimize + progress, under the card.
	controls.go = primary(card, "Optimize", function() BP.RunOptimize() end, 128)
	controls.go:SetHeight(28)
	controls.go:SetPoint("RIGHT", card, "TOPRIGHT", -14, -174)
	controls.card = card
	-- Start over, next to Optimize: the plan and its route cleared, settings kept.
	controls.clear = pill(card, "Clear plan", function() BP.ClearPlan() end, 96)
	controls.clear:SetHeight(28)
	controls.clear:SetPoint("RIGHT", controls.go, "LEFT", -8, 0)
	-- Saved plans: keep this plan under a name (Raid BiS), show one again.
	controls.saved = pill(card, "Saved plans", function(self) savedMenu(self) end, 108)
	controls.saved:SetHeight(28)
	controls.saved:SetPoint("RIGHT", controls.clear, "LEFT", -8, 0)
	controls.saved.tooltip = function(tt)
		tt:AddLine("Saved plans")
		tt:AddLine("Keep this plan under a name, with its pins, and show it again later with no Optimize: good for raid gear, which doesn't change as you level.", 0.7, 0.7, 0.7, true)
	end
	-- Fold the settings away (Edit) or back (Done): there only with a plan to show.
	controls.fold = pill(card, "Edit", function()
		s.planOpen = not s.planOpen or nil
		syncControls()
	end, 72)
	controls.fold:SetHeight(28)
	controls.fold:SetPoint("RIGHT", controls.saved, "LEFT", -8, 0)
	controls.fold.tooltip = function(tt)
		tt:AddLine(s.planOpen and "Fold the settings" or "Change the settings")
		tt:AddLine("Target level, spec, effort and where you like to spend your time. Optimize folds them again.", 0.7, 0.7, 0.7, true)
	end
	-- Folded: what the plan was made with, on two lines.
	controls.foldTitle = text(card, "label", "text")
	controls.foldTitle:SetPoint("TOPLEFT", 16, -11)
	controls.foldTitle:SetPoint("RIGHT", controls.fold, "LEFT", -16, 0)
	controls.foldTitle:SetWordWrap(false)
	controls.foldLine = text(card, "small", "textMuted")
	controls.foldLine:SetPoint("TOPLEFT", controls.foldTitle, "BOTTOMLEFT", 0, -5)
	controls.foldLine:SetPoint("RIGHT", controls.fold, "LEFT", -16, 0)
	controls.foldLine:SetWordWrap(false)
	-- The summary stops before the buttons (it is cut short with "..." if need be;
	-- syncControls anchors it).
	controls.moreSummary:SetWordWrap(false)
	controls.clear.tooltip = function(tt)
		tt:AddLine("Clear plan")
		tt:AddLine("Removes the current plan and its Polestar route. Your settings stay. The menu (top right) resets the window or everything.", 0.7, 0.7, 0.7, true)
	end
	controls.bar = CreateFrame("Frame", nil, card)
	controls.bar:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 1)
	controls.bar:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -1, 1)
	controls.bar:SetHeight(2)
	controls.status = text(p, "small", "textMuted")
	controls.status:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 2, -7)
	controls.status:SetPoint("RIGHT", card, "BOTTOMRIGHT", -150, 0)
	local track = tex(controls.bar, "BACKGROUND", "text", 0.08)
	track:SetAllPoints()
	controls.barFill = tex(controls.bar, "ARTWORK", "accent")
	controls.barFill:SetPoint("TOPLEFT"); controls.barFill:SetPoint("BOTTOMLEFT")
	controls.barFill:SetWidth(1)
	controls.bar:Hide()
	-- Tonight: how long you have to play, one click (the same as Edit's
	-- Session); the plan then orders the most gain into that time.
	controls.tonight = {}
	local SESSION_HOURS = { 0, 1, 2, 4 }
	local prevTonight
	for i = #SESSION_HOURS, 1, -1 do
		local h = SESSION_HOURS[i]
		local b = pill(p, h == 0 and "Any" or (h .. " h"), function()
			s.session = (h > 0) and h or nil
			syncControls()
			BP.RunOptimize()
		end, h == 0 and 40 or 34)
		b:SetHeight(18)
		if prevTonight then b:SetPoint("RIGHT", prevTonight, "LEFT", -4, 0) else b:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", -2, -4) end
		b.tooltip = function(tt)
			tt:AddLine(h == 0 and "Any time" or ("Tonight: " .. h .. (h == 1 and " hour" or " hours")))
			tt:AddLine(h == 0 and "Plan every slot, however long it takes." or "Your plan puts the most gain it can into this time first, runs and quests bundled. The rest waits for another day.", 0.7, 0.7, 0.7, true)
		end
		controls.tonight[h] = b
		prevTonight = b
	end
	controls.tonightLabel = text(p, "small", "textMuted", "RIGHT")
	controls.tonightLabel:SetPoint("RIGHT", prevTonight, "LEFT", -8, 0)
	controls.tonightLabel:SetText("Tonight")
	controls.status:SetPoint("RIGHT", card, "BOTTOMRIGHT", -250, 0)
	controls.resetSkips = text(p, "small", "npc", "RIGHT")
	controls.resetSkips:SetPoint("RIGHT", controls.tonightLabel, "LEFT", -12, 0)
	local rs = CreateFrame("Button", nil, p)
	rs:SetAllPoints(controls.resetSkips)
	rs:SetScript("OnClick", function() wipe(s.skips); BP.RunOptimize() end)

	-- Results list: the column heads ride in the list, right above the rows
	-- (Refresh places them under the effort cards and the grind first).
	p.scroll = scrollArea(p)
	p.scroll:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -26)
	p.scroll:SetPoint("BOTTOMRIGHT", -PAD, 58)
	-- The ladder and effort cards split the list's width: a new width (the
	-- window resized, or first shown) lays them out again, once, next frame.
	local lastW, pendingW = 0, false
	p.scroll.child:HookScript("OnSizeChanged", function(_, w)
		if math.abs((w or 0) - lastW) < 2 or pendingW then return end
		lastW, pendingW = w or 0, true
		local function again() pendingW = false; if plan and p:IsShown() then Refresh() end end
		if C_Timer and C_Timer.After then C_Timer.After(0, again) else again() end
	end)
	local listHead = CreateFrame("Frame", nil, p.scroll.child)
	listHead:SetHeight(22)
	controls.listHead = listHead
	-- Column headings as the Dungeons tab writes them: Label, sentence case.
	local function colHead(s2) local fs = text(listHead, "label", "textMuted"); fs:SetText(s2); return fs end
	local h1 = colHead("Slot"); h1:SetPoint("LEFT", 10, 0)
	local h2 = colHead("Pick"); h2:SetPoint("LEFT", 116, 0)
	local h3 = colHead("Gain"); h3:SetPoint("RIGHT", -10, 0)
	local h4 = colHead("Effort"); h4:SetPoint("CENTER", listHead, "RIGHT", -126, 0)
	local h5 = colHead("Of best"); h5:SetPoint("CENTER", listHead, "RIGHT", -219, 0)
	local lhair = tex(listHead, "ARTWORK", "text", 0.08)
	lhair:SetPoint("BOTTOMLEFT"); lhair:SetPoint("BOTTOMRIGHT"); lhair:SetHeight(1)
	p.empty = text(p, "note", "textMuted", "CENTER")
	p.empty:SetPoint("TOP", p.scroll, "TOP", 0, -40)
	p.empty:SetPoint("LEFT", p.scroll, "LEFT", 40, 0)
	p.empty:SetPoint("RIGHT", p.scroll, "RIGHT", -40, 0)
	p.empty:SetWordWrap(true)
	p.empty:SetText("Pick a target level, effort and what you like to do, then press Optimize.\nStar items in Forever Leveling BiS to have them chosen first.")

	-- Footer.
	local foot = CreateFrame("Frame", nil, p)
	foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT"); foot:SetHeight(52)
	local fbg = tex(foot, "BACKGROUND", "footer")
	fbg:SetAllPoints()
	local fhair = tex(foot, "ARTWORK", "text", 0.08)
	fhair:SetPoint("TOPLEFT"); fhair:SetPoint("TOPRIGHT"); fhair:SetHeight(1)
	frame.summary = text(foot, "small", "textDim")
	frame.summary:SetPoint("LEFT", PAD, 0)
	local routeBtn = primary(foot, "Build Polestar route", function()
		local id, n = BP.BuildRoute(plan)
		if id then BP.Print(string.format("Route ready in Polestar's guide window: %d items.", n))
		else BP.Print("|c" .. BP.Hex("danger") .. tostring(n) .. "|r") end
	end, 190)
	routeBtn:SetPoint("RIGHT", -PAD, 0)
	-- From the plan to what you do with it: the tab you last worked in.
	local nextBtn = pill(routeBtn:GetParent(), "Work through it  " .. BP.InlineIcon("chevron-right", 10, "textDim"), function()
		selectTab(BP.Settings().lastGear or "guide")
	end)
	nextBtn:SetHeight(routeBtn:GetHeight())
	nextBtn:SetPoint("RIGHT", routeBtn, "LEFT", -8, 0)
	local exportBtn = pill(routeBtn:GetParent(), "Export", function() if BP.Export then BP.Export.Toggle() end end)
	exportBtn:SetHeight(routeBtn:GetHeight())
	exportBtn:SetPoint("RIGHT", nextBtn, "LEFT", -8, 0)
	exportBtn.tooltip = function(tt)
		tt:AddLine("Export")
		tt:AddLine("Your plan as text to copy into a file, Discord or a note (Wowhead links if you like), or as a BiS Path string to import later. Import is in there too.", 0.7, 0.7, 0.7, true)
	end
	nextBtn.tooltip = function(tt)
		tt:AddLine("Work through it")
		tt:AddLine("On to the Checklist, Quests, Dungeons or Gear: the one you last used.", 0.7, 0.7, 0.7, true)
	end

	-----------------------------------------------------------------------
	-- Guide page
	local g = pages.guide
	g.scroll = scrollArea(g)
	g.scroll:SetPoint("TOPLEFT", PAD + 4, -PAD)
	g.scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD)

	buildSettings(pages.settings)

	plan = BP.LastPlan
	-- No plan yet: ① Set up. Else the tab you last had open (step ② at first).
	selectTab(plan and (BP.Settings().lastTab or "guide") or "plan")
	Refresh()
	if plan and plan.restored then
		local when = plan.savedAt and date and date("%b %d, %H:%M", plan.savedAt) or "earlier"
		controls.status:SetText("Your plan from " .. when .. "  ·  Optimize to refresh it")
	end
end

do
	local pending = false
	local watch = CreateFrame("Frame")
	for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_INBOX_UPDATE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
		pcall(watch.RegisterEvent, watch, ev)
	end
	watch:SetScript("OnEvent", function()
		if pending or not (pages.guide and pages.guide:IsShown()) then return end
		pending = true
		C_Timer.After(0.3, function()
			pending = false
			if pages.guide and pages.guide:IsShown() then renderGuide(pages.guide) end
		end)
	end)
end

-- The window back in the middle of the screen, on the Plan tab, details closed.
function BP.ResetUI()
	BP.Account().window = {}
	BP.Account().detailsWidth = nil
	if BP.Tracker and BP.Tracker.ResetPosition then BP.Tracker.ResetPosition() end
	if frame then
		frame:ClearAllPoints()
		frame:SetPoint("CENTER")
		frame:SetSize(W, H)
		if flyout then flyout:SetWidth(340) end
		if flyout then flyout:Hide() end
		hideMenu()
		frame:Show()
		selectTab("plan")
	end
	BP.Print("Window reset.")
end

-- The plan changed in place (a pick dropped by Moments' drift): redraw it.
BP._PlanRows = function() return rows end -- (tests)
BP._PlanControls = function() return controls end -- (tests)
function BP.RefreshPlanView()
	if frame and frame:IsShown() then Refresh() end
end

-- The current plan gone: on screen, saved, and its route (with its Polestar tab).
function BP.ClearPlan(quiet)
	BP.LastPlan = nil
	BP.Settings().plan = nil
	if BP.ClearRoute then BP.ClearRoute() end
	if BP.ClearChecklist then BP.ClearChecklist() end
	plan = nil
	if flyout then flyout:Hide() end
	if frame then
		controls.status:SetText("")
		Refresh()
		if pages.guide and pages.guide:IsShown() then renderGuide(pages.guide) end
	end
	BP.Fire("PLAN")
	if not quiet then BP.Print("Plan cleared.") end
end

-- Every choice back to its default, pins and skips too; with `everything`,
-- the plan and its route as well.
function BP.ResetSettings(everything)
	-- Cleared in place: the window's buttons hold this very table.
	local t = BP.Settings()
	local keepPlan, keepRoute, keepPace, keepSaved = t.plan, t.route, t.pace, t.savedPlans
	for k in pairs(t) do t[k] = nil end
	if not everything then t.plan, t.route = keepPlan, keepRoute end
	t.pace = keepPace -- what you've timed is yours; "Forget my pace" clears it
	t.savedPlans = keepSaved -- named plans too: each has its own Delete
	BP.Settings()
	if everything then BP.ClearPlan(true) end
	if frame then syncControls(); Refresh() end
	BP.Print(everything and "Everything reset: settings back to their defaults, plan cleared." or "Settings back to their defaults.")
end

-- The Plan tab's buttons redrawn after a setting changed elsewhere (Sets' level 60).
function BP.SyncControls() if frame then syncControls() end end

function BP.Toggle(tab)
	-- A frame is shown as soon as it is made: the first call opens it, never
	-- toggles it shut again (that took two /bpath to open the window).
	local fresh = not frame
	if fresh then build() end
	if not fresh and frame:IsShown() and not tab then frame:Hide() return end
	frame:Show()
	if tab then selectTab(tab) end
	syncControls()
end

-- Not /bis: that is Forever Leveling BiS's own command.
SLASH_BISPATH1 = "/bispath"
SLASH_BISPATH2 = "/bpath"
SlashCmdList.BISPATH = function(msg)
	msg = (msg or ""):lower()
	if msg == "guide" or msg == "checklist" or msg == "list" then BP.Toggle("guide")
	elseif msg:match("^raids why") then
		if BP.RaidLoot then BP.RaidLoot.Explain(msg:match("^raids why%s*(.*)$")) end
	elseif msg == "raids" then
		if BP.Journal and BP.Journal.state then BP.Journal.state.sel = nil end
		BP.Toggle("raids")
	elseif msg == "why" or msg:match("^why%s") then
		-- /bpath why: every slot's candidates, best first: score, the set bonus
		-- share in it, where from (/bpath why <slot> for one). Kept whole as
		-- BiSPathChar.whyCheck (after a /reload) for a bug report; chat gets
		-- each slot's top three.
		local want = msg:match("^why%s+(.+)$")
		if want == "all" then want = nil end
		local p, lines = BP.LastPlan, {}
		local function P(m, quiet) lines[#lines + 1] = m; if not quiet then BP.Print(m) end end
		local found = false
		for _, e in ipairs(p and p.slots or {}) do
			local k, l = e.slot.key, (e.slot.label or ""):lower()
			if not want or k == want or l == want or k:find("^" .. want) then
				found = true
				P(string.format("%s: pick %s (%s)", e.slot.label, e.pick and itemName(e.pick.id) or "none", tostring(e.why)))
				for i, c in ipairs(e.whyTop or {}) do
					P(string.format("  %d. %s  %.1f (set bonus %.1f)  %s%s", i, itemName(c.id), c.score or 0, c.bonus or 0,
						c.kind and tostring(c.kind) or "no source", c.over and " (over effort)" or ""), want == nil and i > 3)
				end
				if not e.whyTop then P("  (Optimize once for the list.)") end
				if want then break end
			end
		end
		if not found then P(p and ("No slot '" .. tostring(want) .. "' in the plan (head, shoulder, chest, legs, mainhand...).") or "No plan yet: Optimize first.") end
		if p then P(string.format("(%s, %s effort; the whole list is kept with your settings after a /reload)", tostring(p.targetMode), tostring(p.effort))) end
		if type(BiSPathChar) == "table" then BiSPathChar.whyCheck = { at = time and time() or 0, lines = lines } end
	elseif msg:match("^sets why") then
		if BP.Sets then BP.Sets.Explain() end
	elseif msg == "sets" then BP.Toggle("sets")
	elseif msg == "dungeons" or msg == "journal" then BP.Toggle("dungeons")
	elseif msg == "log" then BP.PrintLog()
	elseif msg == "reset ui" or msg == "resetui" then BP.ResetUI()
	elseif msg == "reset settings" then BP.ResetSettings()
	elseif msg == "reset plan" or msg == "clear" then BP.ClearPlan()
	elseif msg == "reset all" or msg == "reset everything" then BP.ResetSettings(true)
	elseif msg == "reset" or msg == "reset cache" then BP.ClearCache(); BP.Print("Caches cleared.")
	elseif msg == "reset pace" then BP.ForgetPace()
	elseif msg == "zone" then if BP.Zone then BP.Zone.Explain() end
	elseif msg == "progress" then if BP.Moments then BP.Moments.PrintProgress() end
	elseif msg == "recap" or msg == "session" then if BP.Journey then BP.Journey.PrintRecap() end
	elseif msg == "export" or msg == "share" then if BP.Export then BP.Export.Show() end
	elseif msg == "import" then if BP.Export then BP.Export.Show("import") end
	elseif msg == "ah" then if BP.AH then BP.AH.Show() end
	elseif msg == "ahlog" then if BP.AH then BP.AH.PrintLog() end
	elseif msg == "alts" then if BP.Alts then BP.Alts.Record(false); BP.Alts.Clear(); BP.Alts.Announce() end
	elseif msg == "tracker" then if BP.Tracker then BP.Tracker.Toggle() end
	elseif msg == "help" then
		BP.Print("/bpath  ·  go  ·  list  ·  tracker  ·  log  ·  reset ui  ·  reset plan  ·  reset settings  ·  zone  ·  progress  ·  recap  ·  export  ·  import  ·  alts  ·  ah  ·  reset all  ·  reset pace  ·  reset cache")
	elseif msg == "go" or msg == "optimize" then BP.Toggle("plan"); BP.RunOptimize()
	else BP.Toggle() end
end

function BiSPath_OnCompartmentClick() BP.Toggle() end

-- The drawing kit and lookups the tracker shares (Tracker.lua).
BP.UIKit = {
	tex = tex, text = text, pill = pill, primary = primary, colored = colored, scrollArea = scrollArea,
	itemName = itemName, itemIcon = itemIcon, itemColor = itemColor, sourceText = sourceText,
	nextPlace = nextPlace, zoneName = zoneName, npcName = npcName, MEDIA = MEDIA,
}

---------------------------------------------------------------------------
-- Quest-start items: the Head of Ossirian's tooltip says it starts a chain
-- toward one of your picks.
---------------------------------------------------------------------------

local startIndex, startIndexFor, startIndexAt
local START_INDEX_TTL = 30 -- seconds: chain progress moves on

-- item id -> { e (the pick), step, total, title } for every item that starts
-- a quest still to do in a plan pick's chain (or the reward quest itself).
local function buildStartIndex(p)
	local idx = {}
	local C = codex()
	if not (p and p.slots and C and C.Quest) then return idx end
	for _, e in ipairs(p.slots) do
		local row = e.pick and e.src and e.src.row
		local qid = row and row.type == "quest" and row.src and row.src.quest
		if qid then
			local chain = chainSteps(qid)
			local steps = chain and chain.steps or { { id = qid, state = "open" } }
			for i, s in ipairs(steps) do
				local q = s.state ~= "done" and not s.skipped and C.Quest(s.id)
				local item = q and q.start and q.start.item and q.start.item[1]
				if item and not idx[item] then
					idx[item] = { e = e, step = i, total = #steps, title = s.title or q.title }
				end
			end
		end
	end
	return idx
end

-- The tooltip line for an item that starts a quest toward your plan, or nil.
function BP.StartItemLine(itemId)
	local p = BP.LastPlan
	if not (p and itemId) then return nil end
	local now = GetTime and GetTime() or 0
	if startIndexFor ~= p or not startIndexAt or now - startIndexAt > START_INDEX_TTL then
		local C = codex()
		if not (C and C.Quest) then return nil end -- the Codex isn't loaded yet: try next hover
		startIndex, startIndexFor, startIndexAt = buildStartIndex(p), p, now
	end
	local hit = startIndex[itemId]
	if not hit then return nil end
	local e = hit.e
	return "Starts " .. colored("quest", hit.title or "a quest")
		.. (hit.total > 1 and colored("textMuted", string.format(" (step %d of %d)", hit.step, hit.total)) or "")
		.. ": toward " .. colored("item", itemName(e.pick.id)) .. colored("textMuted", ", your " .. (e.slot and e.slot.label or "") .. " pick")
end

local function onItemTooltip(tt)
	if not (tt and tt.GetItem) then return end
	local ok, _, link = pcall(tt.GetItem, tt)
	local id = ok and link and tonumber(link:match("item:(%d+)"))
	local line = id and BP.StartItemLine(id)
	if line then
		tt:AddLine("|c" .. BP.Hex("accent") .. "BiS Path|r  " .. line, 1, 1, 1, true)
		if tt.Show then tt:Show() end
	end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) pcall(onItemTooltip, tt) end)
elseif GameTooltip and GameTooltip.HookScript then
	pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt) pcall(onItemTooltip, tt) end)
	if ItemRefTooltip and ItemRefTooltip.HookScript then
		pcall(ItemRefTooltip.HookScript, ItemRefTooltip, "OnTooltipSetItem", function(tt) pcall(onItemTooltip, tt) end)
	end
end
