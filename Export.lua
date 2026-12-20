local _, ns = ...
local BP = ns.BP

-- Export and import. Add-ons can't read or write files, so both go through
-- the clipboard: a copy box with the text selected (Ctrl+C), and a paste box
-- (Ctrl+V). Two forms: text for people (with Wowhead links if you like) and
-- a BiS Path string (!BP1!...) that BiS Path reads back: the plan's item
-- for each slot, its spec and level, kept in a file or sent to a friend.
local X = {}
BP.Export = X

local KIND = { quests = "Quest", dungeons = "Dungeon", raids = "Raid", farming = "Farm", crafting = "Craft", vendors = "Vendor",
	pvp = "PvP", faire = "Faire", auction = "Auction House", owned = "Yours" }
local LINK = "https://www.wowhead.com/forever/item="

local function opts()
	local s = BP.Settings()
	if type(s.export) ~= "table" then s.export = { links = false, best = false, done = true, form = "text" } end
	return s.export
end
X.Options = opts

-- Chat colours, icons and links out: plain text.
local function plain(t)
	t = tostring(t or "")
	t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|H.-|h(.-)|h", "%1")
	return t
end

local function pad(t, n)
	t = plain(t)
	if #t >= n then return t .. " " end
	return t .. string.rep(" ", n - #t)
end

local function specName(spec)
	spec = tostring(spec or "")
	return (BP.SPEC_NAMES and BP.SPEC_NAMES[spec:lower()]) or (spec:gsub("^%l", string.upper))
end

-- Where a pick comes from, in a few words: "Dungeon: Guard Mol'dar, Dire Maul".
function X.SourceText(src)
	if type(src) ~= "table" then return "" end
	local row = src.row or {}
	local what = row.label or ""
	local where = (src.bundle and src.bundle.name) or row.zone
	local t = (KIND[src.kind] or tostring(src.kind or "")) .. (what ~= "" and (": " .. what) or "")
	if where and where ~= "" and where ~= what then t = t .. ", " .. where end
	return plain(t)
end

local function slotLabel(e)
	local sl = e.slot
	return type(sl) == "table" and (sl.label or sl.key) or tostring(sl)
end

-- The plan as text. o: { links, best, done } (Settings' last choice when nil).
function X.Text(plan, o)
	plan = plan or BP.LastPlan
	o = o or opts()
	if not (plan and plan.slots) then return "BiS Path: no plan yet. Press Optimize first." end
	local out = {}
	local toGet = 0
	for _, e in ipairs(plan.slots) do
		if e.pick and e.src and not e.have and not e.small then toGet = toGet + 1 end
	end
	local head = { "BiS Path", specName(plan.spec), "level " .. tostring(plan.target or "?") }
	if BP.PlanEffortText then head[#head + 1] = plain(BP.PlanEffortText(plan)) end
	head[#head + 1] = toGet .. (toGet == 1 and " pick" or " picks") .. " to get"
	if plan.seconds and plan.seconds > 0 and BP.EffortText then head[#head + 1] = plain(BP.EffortText(plan.seconds)) .. " in all" end
	if plan.savedName then head[#head + 1] = "\"" .. plan.savedName .. "\"" end
	out[#out + 1] = table.concat(head, " - ")
	out[#out + 1] = ""
	-- The columns as wide as the longest slot and item name, plus two.
	local slotW, nameW = 0, 0
	for _, e in ipairs(plan.slots) do
		slotW = math.max(slotW, #plain(slotLabel(e)))
		if e.pick then nameW = math.max(nameW, #plain(BP.ItemName(e.pick.id))) end
	end
	slotW, nameW = slotW + 2, nameW + 2
	for _, e in ipairs(plan.slots) do
		local id = e.pick and e.pick.id
		local done = e.have or (not e.pick and e.keep)
		if id and (o.done or not done) then
			local bits = {}
			if e.have then
				bits[#bits + 1] = e.inBags and "have (in your bags)" or "have"
			else
				bits[#bits + 1] = X.SourceText(e.src or e.pick.src)
				-- As the Plan tab times it: with the trip there, and a run shared
				-- with another pick counted once ("+40 min shared").
				local sec = (BP.PickSeconds and BP.PickSeconds(e)) or (e.src and e.src.seconds) or (e.pick.src and e.pick.src.seconds)
				if sec and BP.EffortText then
					local t = plain(BP.EffortText(sec))
					if e.added and not e.marginal then t = "+" .. t:gsub("^~", "") .. " shared" end
					bits[#bits + 1] = t
				end
				if e.gainPct then bits[#bits + 1] = string.format("+%d%%", math.floor(e.gainPct + 0.5)) end
			end
			if e.why == "pinned" then bits[#bits + 1] = "pinned" end
			out[#out + 1] = pad(slotLabel(e), slotW) .. pad(BP.ItemName(id), nameW) .. table.concat(bits, " - ")
			-- (A link on its own line: long lines wrapped in the box and in chat.)
			if o.links then out[#out + 1] = pad("", slotW) .. LINK .. id end
			local best = e.top and e.top[1]
			if o.best and best and best ~= id then
				out[#out + 1] = pad("", slotW) .. "BiS: " .. BP.ItemName(best)
				if o.links then out[#out + 1] = pad("", slotW) .. LINK .. best end
			end
		elseif not id and o.done then
			out[#out + 1] = pad(slotLabel(e), slotW) .. "nothing in your plan"
		end
	end
	return table.concat(out, "\n")
end


---------------------------------------------------------------------------
-- The BiS Path string: !BP1!n=<name>;c=<class>;s=<spec>;t=<level>;
-- p=<slot>:<item>[*],...! (* = pinned in the plan it came from)
---------------------------------------------------------------------------

local PREFIX = "!BP1!"
local function clean(t) return (tostring(t or ""):gsub("[;=!,:%*|]", ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function X.String(plan, name)
	plan = plan or BP.LastPlan
	if not (plan and plan.slots) then return nil end
	local _, classFile = UnitClass("player")
	local parts = {}
	for _, e in ipairs(plan.slots) do
		local key = type(e.slot) == "table" and e.slot.key or e.slot
		local id = e.pick and e.pick.id
		if key and id then parts[#parts + 1] = key .. ":" .. id .. (e.why == "pinned" and "*" or "") end
	end
	local f = { "n=" .. clean(name or plan.savedName or (specName(plan.spec) .. " plan")), "c=" .. clean(plan.classFile or classFile),
		"s=" .. clean(plan.spec), "t=" .. tostring(tonumber(plan.target) or 60), "p=" .. table.concat(parts, ",") }
	return PREFIX .. table.concat(f, ";") .. "!"
end

-- A string back to { name, class, spec, target, slots = { key = { id, pinned } }, count, pinned }, or nil, why.
function X.Parse(str)
	-- (Line breaks out, as a paste may wrap it; spaces in the name kept.)
	str = tostring(str or ""):gsub("[\r\n]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	local body = str:match("!BP1!(.-)!$") or str:match("!BP1!(.+)$")
	if not body then return nil, "That isn't a BiS Path string (it starts with !BP1!)." end
	local d = { slots = {}, count = 0, pinned = 0 }
	local known = {}
	for _, sl in ipairs(BP.SLOTS) do known[sl.key] = true end
	for field in body:gmatch("[^;]+") do
		local k, v = field:match("^(%a)=(.*)$")
		if k == "n" then d.name = v
		elseif k == "c" then d.class = v
		elseif k == "s" then d.spec = v ~= "" and v or nil
		elseif k == "t" then d.target = tonumber(v)
		elseif k == "p" then
			for key, id, star in v:gmatch("(%w+):(%d+)(%*?)") do
				if known[key] then
					d.slots[key] = { id = tonumber(id), pinned = star == "*" }
					d.count = d.count + 1
					if star == "*" then d.pinned = d.pinned + 1 end
				end
			end
		end
	end
	if d.count == 0 then return nil, "The string has no items in it." end
	return d
end

-- Its items as your pins: every slot ("all": the same plan), or only the
-- ones it had pinned ("pins": the plan compares the rest). Its spec and
-- level too, then Optimize, and the plan is kept under its name.
local pendingName
function X.Import(d, mode)
	if not d then return false end
	local _, classFile = UnitClass("player")
	if d.class and d.class ~= "" and classFile and d.class ~= classFile then
		BP.Print("That plan is for another class (" .. d.class .. "): not imported.")
		return false
	end
	local s = BP.Settings()
	s.pins = s.pins or {}
	for key, it in pairs(d.slots) do
		if mode == "all" or it.pinned then
			s.pins[key] = it.id
			if s.skips then s.skips[it.id] = nil end
		end
	end
	if d.spec then s.specMode = "pin:" .. d.spec end
	if d.target and d.target >= 1 and d.target <= 60 then
		if d.target == 60 and s.targetMode ~= "bis" then s.targetMode, s.target = "prebis", nil else BP.SetTargetLevel(d.target) end
	end
	pendingName = (d.name and d.name ~= "") and d.name or "Imported"
	BP.Print("Imported " .. pendingName .. ". Optimizing; it's kept under Saved plans when done.")
	if BP.RunOptimize then BP.RunOptimize() end
	return true
end
BP.On("PLAN", function()
	if not pendingName or not BP.LastPlan then return end
	local name = pendingName
	pendingName = nil
	if BP.SavePlanAs and BP.SavePlanAs(name, BP.LastPlan) then BP.Print("Saved as \"" .. name .. "\".") end
end)

---------------------------------------------------------------------------
-- The window: Export (Text or BiS Path string) and Import, one at a time.
---------------------------------------------------------------------------

local win

local function setText(t)
	win.text = t
	win.box:SetText(t or "")
	win.box:SetCursorPosition(0)
	if win.mode == "export" then win.box:HighlightText() end
	win.box:SetFocus()
end

local function preview()
	local d, why = X.Parse(win.box:GetText())
	win.parsed = d
	if not d then
		win.status:SetText((win.box:GetText() or "") == "" and "Paste a BiS Path string here (Ctrl+V, or Cmd+V on a Mac)." or why)
		win.status:SetTextColor(BP.Color((win.box:GetText() or "") == "" and "textMuted" or "warning"))
	else
		local _, classFile = UnitClass("player")
		local other = d.class and classFile and d.class ~= classFile
		win.status:SetText(string.format("%s  -  %s%s, level %s  -  %d slots, %d pinned%s", d.name or "Plan", specName(d.spec or "?"),
			d.class and (" " .. d.class:lower():gsub("^%l", string.upper)) or "", tostring(d.target or "?"), d.count, d.pinned,
			other and "  -  another class: can't import" or ""))
		win.status:SetTextColor(BP.Color(other and "warning" or "success"))
	end
	win.all:SetShown(d ~= nil); win.pins:SetShown(d ~= nil and d.pinned > 0)
end

local function refresh()
	if not win then return end
	local o = opts()
	local ex = win.mode == "export"
	win.title:SetText(ex and "Export plan" or "Import plan")
	win.tabExport:SetOn(ex); win.tabImport:SetOn(not ex)
	for _, b in ipairs({ win.text_, win.string_, win.links, win.best, win.done, win.again }) do b:SetShown(ex) end
	win.status:SetShown(not ex)
	win.all:SetShown(false); win.pins:SetShown(false)
	win.well:ClearAllPoints(); win.well:SetPoint("TOPLEFT", 16, -94); win.well:SetPoint("BOTTOMRIGHT", -16, ex and 16 or 56)
	if ex then
		local str = o.form == "string"
		win.text_:SetOn(not str); win.string_:SetOn(str)
		win.links:SetOn(o.links); win.best:SetOn(o.best); win.done:SetOn(o.done)
		win.links:SetEnabled(not str); win.best:SetEnabled(not str); win.done:SetEnabled(not str)
		win.links:SetAlpha(str and 0.4 or 1); win.best:SetAlpha(str and 0.4 or 1); win.done:SetAlpha(str and 0.4 or 1)
		win.hint:SetText(str and "The BiS Path string: Ctrl+C (Cmd+C), keep it in a file or send it. Import reads it back."
			or "It's selected: press Ctrl+C (Cmd+C on a Mac), then paste it into a file, Discord or a note.")
		setText(str and (X.String(BP.LastPlan) or "No plan yet. Press Optimize first.") or X.Text(BP.LastPlan, o))
	else
		win.hint:SetText("Paste a BiS Path string (!BP1!...), from Export or a friend. Its items become your pins.")
		win.text = nil
		win.box:SetText("")
		win.box:SetFocus()
		preview()
	end
end
X.Refresh = refresh

local function build()
	local K = BP.UIKit
	win = CreateFrame("Frame", "BiSPathExport", UIParent)
	win.mode = "export"
	win:SetSize(760, 460)
	win:SetPoint("CENTER")
	win:SetFrameStrata("DIALOG")
	win:SetMovable(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	win:SetClampedToScreen(true)
	win.bg = K.tex(win, "BACKGROUND", "bg"); win.bg:SetAllPoints()
	BP.Border(win, 1, 1, 1, 0.14)
	if UISpecialFrames then table.insert(UISpecialFrames, "BiSPathExport") end -- Esc closes it

	win.title = K.text(win, "heading", "text"); win.title:SetPoint("TOPLEFT", 16, -14)
	win.hint = K.text(win, "small", "textMuted"); win.hint:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -4)
	win.close = K.pill(win, "Close", function() win:Hide() end)
	win.close:SetPoint("TOPRIGHT", -14, -12)
	-- Export | Import, at the top right.
	win.tabImport = K.pill(win, "Import", function() win.mode = "import"; refresh() end)
	win.tabImport:SetPoint("RIGHT", win.close, "LEFT", -14, 0)
	win.tabExport = K.pill(win, "Export", function() win.mode = "export"; refresh() end)
	win.tabExport:SetPoint("RIGHT", win.tabImport, "LEFT", -6, 0)

	-- Export's options, side by side: the form, then what the text holds.
	local function set(key, val, tip, label)
		local b = K.pill(win, label, function() local o = opts(); if val == nil then o[key] = not o[key] else o[key] = val end; refresh() end)
		b.tooltip = function(tt) tt:AddLine(label); tt:AddLine(tip, 0.7, 0.7, 0.7, true) end
		return b
	end
	win.text_ = set("form", "text", "Your plan as lines to read: slot, item, where from, time, gain.", "Text")
	win.string_ = set("form", "string", "One line BiS Path reads back with Import: keep it in a file, or send it to a friend.", "BiS Path string")
	win.links = set("links", nil, "A Wowhead (Forever) link under each item, for Discord or a guildmate.", "Wowhead links")
	win.best = set("best", nil, "The slot's best item under the pick, when it's another one.", "With BiS")
	win.done = set("done", nil, "The slots you already have the pick for (\"have\").", "Done slots")
	win.text_:SetPoint("TOPLEFT", 16, -60)
	win.string_:SetPoint("LEFT", win.text_, "RIGHT", 6, 0)
	win.links:SetPoint("LEFT", win.string_, "RIGHT", 20, 0)
	win.best:SetPoint("LEFT", win.links, "RIGHT", 6, 0)
	win.done:SetPoint("LEFT", win.best, "RIGHT", 6, 0)
	win.again = K.pill(win, "Select all", function() refresh() end)
	win.again:SetPoint("TOPRIGHT", -14, -60)

	-- The box: Export's can't be changed (a change puts it back); Import's
	-- takes your paste.
	local well = CreateFrame("Frame", nil, win)
	well.bg = K.tex(well, "BACKGROUND", "panelAlt"); well.bg:SetAllPoints()
	win.well = well
	local sf = CreateFrame("ScrollFrame", nil, well)
	sf:SetPoint("TOPLEFT", 10, -8); sf:SetPoint("BOTTOMRIGHT", -10, 8)
	local box = CreateFrame("EditBox", nil, sf)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetFontObject(ChatFontNormal)
	box:SetJustifyH("LEFT")
	box:SetWidth(700)
	box:SetScript("OnEscapePressed", function() win:Hide() end)
	box:SetScript("OnTextChanged", function(self, user)
		if win.mode == "import" then preview() return end
		if user and win.text and self:GetText() ~= win.text then self:SetText(win.text); self:HighlightText() end
	end)
	box:SetScript("OnCursorChanged", function(_, _, y, _, h)
		local top, view = sf:GetVerticalScroll(), sf:GetHeight()
		y = -(y or 0)
		if y < top then sf:SetVerticalScroll(y)
		elseif y + (h or 0) > top + view then sf:SetVerticalScroll(y + (h or 0) - view) end
	end)
	sf:SetScrollChild(box)
	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(self, d)
		local max = math.max(0, box:GetHeight() - self:GetHeight())
		self:SetVerticalScroll(math.min(max, math.max(0, self:GetVerticalScroll() - d * 40)))
	end)
	well:EnableMouse(true)
	well:SetScript("OnMouseDown", function() box:SetFocus() end)
	win.box, win.scroll = box, sf

	-- Import's foot: what the string holds, and the two ways in.
	win.status = K.text(win, "small", "textMuted")
	win.status:SetPoint("BOTTOMLEFT", 16, 22)
	win.status:SetPoint("RIGHT", win, "RIGHT", -330, 0)
	win.status:SetWordWrap(false); win.status:SetJustifyH("LEFT")
	win.all = K.primary(win, "Import: pin every slot", function()
		if X.Import(win.parsed, "all") then win:Hide() end
	end, 200)
	win.all:SetPoint("BOTTOMRIGHT", -16, 12)
	win.pins = K.pill(win, "Only its pins", function()
		if X.Import(win.parsed, "pins") then win:Hide() end
	end)
	win.pins:SetHeight(32)
	win.pins:SetPoint("RIGHT", win.all, "LEFT", -8, 0)
	win.pins.tooltip = function(tt)
		tt:AddLine("Only its pins")
		tt:AddLine("Pin only the slots the plan had pinned; your plan compares the rest.", 0.7, 0.7, 0.7, true)
	end
end

function X.Show(mode)
	if not win then build() end
	win.mode = mode or "export"
	win:Show()
	refresh()
end

function X.Toggle()
	if win and win:IsShown() then win:Hide() else X.Show() end
end
