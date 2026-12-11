-- The game's calendar, for the Darkmoon Faire: open now, until when, where,
-- and when it comes next. A Faire pick gets the window (the tracker and
-- Plan tab), and in its last days it goes first in the tracker with "ride
-- there now", and a last-chance note in chat. Read from C_Calendar (the
-- holiday as the game lists it), so it follows Forever's own schedule.
local _, ns = ...
local BP = ns.BP

local E = {}
BP.Events = E

E.SOON_DAYS = 3 -- the Faire's last days: its picks first, "ride there now"
local DAY = 86400

-- A calendar time ({ year, month, monthDay, hour, minute }) as seconds, on
-- the same clock as now() (both the realm's calendar time).
local function stamp(t)
	if type(t) ~= "table" or not t.year then return nil end
	local ok, v = pcall(time, { year = t.year, month = t.month, day = t.monthDay, hour = t.hour or 0, min = t.minute or 0, sec = 0 })
	return ok and v or nil
end

local function now()
	local D = C_DateAndTime
	local t = D and D.GetCurrentCalendarTime and D.GetCurrentCalendarTime()
	return stamp(t) or (time and time()) or 0, t
end
E.Now = now -- (tests)

-- Where it is, from the holiday's text (the game says "... in Mulgore").
local PLACES = { "Mulgore", "Elwynn Forest", "Elwynn", "Terokkar Forest", "Stormwind", "Thunder Bluff" }
local function placeOf(text)
	if type(text) ~= "string" or (issecretvalue and issecretvalue(text)) then return nil end
	for _, p in ipairs(PLACES) do
		if text:find(p, 1, true) then
			if p == "Elwynn" then return "Elwynn Forest" end
			if p == "Thunder Bluff" then return "Mulgore" end
			if p == "Stormwind" then return "Elwynn Forest" end
			return p
		end
	end
end

-- Whether a calendar event is the Faire: true, false, or nil when the client
-- keeps its text secret (in an instance), so it can't be read.
local function isFaire(ev)
	local rawTitle, rawTex = ev.title, ev.iconTexture
	if (issecretvalue and (issecretvalue(rawTitle) or issecretvalue(rawTex))) then return nil end
	local title = type(rawTitle) == "string" and rawTitle:lower() or ""
	local tex = (type(rawTex) == "string" or type(rawTex) == "number") and tostring(rawTex):lower() or ""
	return title:find("darkmoon", 1, true) ~= nil or tex:find("darkmoon", 1, true) ~= nil
end

-- Every Faire the calendar shows this month and the next two:
-- { start, finish (seconds), place }, soonest first.
local cache, cachedAt, asked = nil, 0, false
local function scan()
	local C = C_Calendar
	if not (C and C.GetNumDayEvents and C.GetDayEvent and C.GetMonthInfo) then return {} end
	-- The calendar loads its months on request; CALENDAR_UPDATE_EVENT_LIST answers.
	if not asked and C.OpenCalendar then asked = true; pcall(C.OpenCalendar) end
	-- Offsets count from the month the calendar shows: only read while it shows
	-- this one (someone browsing it moves them).
	local _, today = now()
	local okM, info = pcall(C.GetMonthInfo, 0)
	if not (okM and info and today and info.month == today.month and info.year == today.year) then
		if CalendarFrame and CalendarFrame:IsShown() then return cache or {} end
		if C.SetAbsMonth and today then pcall(C.SetAbsMonth, today.month, today.year) end
	end
	local out, seen = {}, {}
	for offset = 0, 2 do
		local okI, mi = pcall(C.GetMonthInfo, offset)
		for day = 1, (okI and mi and mi.numDays) or 0 do
			local okN, n = pcall(C.GetNumDayEvents, offset, day)
			for i = 1, (okN and n) or 0 do
				local okE, ev = pcall(C.GetDayEvent, offset, day, i)
				local faire = okE and type(ev) == "table" and isFaire(ev)
				-- Secret (in an instance): keep what was read outside.
				if faire == nil and okE and type(ev) == "table" then return cache or {} end
				if faire then
					local s, f = stamp(ev.startTime), stamp(ev.endTime)
					local key = tostring(s) .. ":" .. tostring(f)
					if s and f and not seen[key] then
						seen[key] = true
						local place
						if C.GetHolidayInfo then
							local okH, h = pcall(C.GetHolidayInfo, offset, day, i)
							if okH and type(h) == "table" then place = placeOf(h.description) or placeOf(h.name) end
						end
						out[#out + 1] = { start = s, finish = f, place = place or placeOf(ev.title) }
					end
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.start < b.start end)
	return out
end

function E.Forget() cache = nil end

-- The Faire now: { open, finish, start (the next one's, closed), place,
-- daysLeft (open: whole days left, 0 on its last day), soon (open, and
-- ending within SOON_DAYS) }, or nil when the calendar knows no Faire.
function E.Faire()
	local t = now()
	if not cache or t - cachedAt > 60 then cache, cachedAt = scan(), t end
	for _, f in ipairs(cache) do
		if t < f.finish then
			local open = t >= f.start
			local left = open and math.floor((f.finish - t) / DAY) or nil
			return { open = open, start = f.start, finish = f.finish, place = f.place, daysLeft = left,
				soon = open and (f.finish - t) <= E.SOON_DAYS * DAY or false }
		end
	end
	return nil
end

-- A pick (a plan entry) from the Faire.
function E.IsFaire(e)
	local src = e and (e.src or (e.pick and e.pick.src))
	return src and src.kind == "faire" or false
end

local WEEKDAY = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local function dayName(stampV)
	local ok, d = pcall(date, "*t", stampV)
	if not (ok and d) then return "?" end
	return WEEKDAY[d.wday] or "?"
end
local function dateText(stampV)
	local ok, s = pcall(date, "%b %d", stampV)
	return ok and s and s:gsub(" 0", " ") or "?"
end

-- Short words for a Faire pick: "Faire ends Monday" (open, its last days),
-- "Faire until Mon Dec 14" (open), "Faire Jan 4" (closed: when it's back),
-- and the color ("warning" for the last days, else "textMuted").
function E.FaireTag()
	local f = E.Faire()
	if not f then return nil end
	if f.open then
		if f.soon then return "Faire ends " .. (f.daysLeft == 0 and "today" or dayName(f.finish)), "warning" end
		return "Faire until " .. dateText(f.finish), "textMuted"
	end
	return "Faire " .. dateText(f.start), "textMuted"
end

-- One sentence for a tooltip or the tracker's now line.
function E.FaireLine()
	local f = E.Faire()
	if not f then return nil end
	local where = f.place and (" in " .. f.place) or ""
	if f.open then
		local when = f.daysLeft == 0 and "today" or (dayName(f.finish) .. ", " .. dateText(f.finish))
		if f.soon then return "The Darkmoon Faire" .. where .. " ends " .. when .. ": ride there now.", "warning" end
		return "The Darkmoon Faire is open" .. where .. " until " .. when .. ".", "success"
	end
	return "The Darkmoon Faire is closed: it's back " .. dayName(f.start) .. ", " .. dateText(f.start) .. where .. ".", "textMuted"
end

-- The plan's Faire picks you don't have yet.
local function fairePicks()
	local out = {}
	for _, e in ipairs(BP.LastPlan and BP.LastPlan.slots or {}) do
		if e.pick and not e.have and E.IsFaire(e) then out[#out + 1] = e end
	end
	return out
end
E.FairePicks = fairePicks

-- In the Faire's last days, once a day: an important note naming its picks.
function E.Remind()
	local f = E.Faire()
	if not (f and f.soon) then return false end
	local picks = fairePicks()
	if #picks == 0 then return false end
	local s = BP.Settings()
	local key = tostring(f.finish) .. ":" .. tostring(f.daysLeft)
	if s.faireNoted == key then return false end
	s.faireNoted = key
	local names = {}
	for i, e in ipairs(picks) do
		if i > 3 then break end
		names[#names + 1] = (BP.UIKit and BP.UIKit.itemName(e.pick.id)) or ("item " .. e.pick.id)
	end
	return BP.Note("|c" .. BP.Hex("warning") .. "Last chance:|r " .. (E.FaireLine() or "")
		.. " Your plan's " .. table.concat(names, ", ") .. (#picks > 3 and (" and " .. (#picks - 3) .. " more") or "")
		.. (#picks == 1 and " is" or " are") .. " there.", true)
end

BP.On("LOGIN", function()
	local f = CreateFrame("Frame")
	pcall(f.RegisterEvent, f, "CALENDAR_UPDATE_EVENT_LIST")
	pcall(f.RegisterEvent, f, "PLAYER_ENTERING_WORLD")
	f:SetScript("OnEvent", function(_, ev)
		if ev == "CALENDAR_UPDATE_EVENT_LIST" then E.Forget() end
		if C_Timer and C_Timer.After then
			C_Timer.After(5, function()
				pcall(E.Remind)
				if BP.Tracker and BP.Tracker.Refresh then pcall(BP.Tracker.Refresh) end
			end)
		end
	end)
end)
BP.On("PLAN", function() pcall(E.Remind) end)
