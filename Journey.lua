local _, ns = ...
local BP = ns.BP

-- The journey: how far along your plan you are (the header's path meter), a
-- small cheer when a slot or a Tier 0.5 step gets done, and what this
-- session brought (/bpath recap, and the meter's tooltip).
local J = {}
BP.Journey = J

local SESSION_GAP = 30 * 60 -- a login this long after the last one starts a new session (a /reload doesn't)

-- Kept per character, beside the settings: { session, pathKey, pathDone, chainDone }.
local function char()
	BiSPathChar = BiSPathChar or {}
	BiSPathChar.journey = BiSPathChar.journey or {}
	return BiSPathChar.journey
end

local function worn(id)
	return id and IsEquippedItem and IsEquippedItem(id) and true or false
end

-- Your plan's slots: done (you wear the pick, or nothing in your plan beats
-- what you have) of all. -> done, total
function J.PathDone(plan)
	plan = plan or BP.LastPlan
	if not (plan and plan.slots) then return 0, 0 end
	local done, total = 0, 0
	-- (As the Gear tab counts: a slot the plan has nothing for isn't one.)
	local M = BP.Moments
	for _, e in ipairs(plan.slots) do
		if e.pick or e.have or e.keep then
			total = total + 1
			local base = e.pick and M and M.BaseInHand and M.BaseInHand(e.pick.id)
			if e.have or e.keep or worn(e.pick and e.pick.id) or base then done = done + 1 end
		end
	end
	return done, total
end

local function chainDone()
	local c = BP.Sets and BP.Sets.Chain and BP.Sets.Chain()
	if not (c and c.total and c.total > 0 and c.started) then return nil end
	return c.done, c.total, c
end

-- This session's start: gear score, slots done, Tier 0.5 steps; a new one
-- after a long gap. -> the session table
function J.Session(fresh)
	local c = char()
	local now = time and time() or 0
	local s = c.session
	if fresh or not s or (now - (s.seen or 0)) > SESSION_GAP then
		local done = J.PathDone()
		s = { at = now, seen = now, done = done, chain = chainDone(), got = 0,
			score = BP.Moments and BP.Moments.GearScore and BP.Moments.GearScore() or nil }
		c.session = s
	end
	s.seen = now
	return s
end

-- What this session brought: { lines }, each a short phrase.
function J.Recap()
	local s = J.Session()
	local out = {}
	local now = time and time() or s.at
	local mins = math.floor(((now - (s.at or now)) / 60) + 0.5)
	local done, total = J.PathDone()
	if total > 0 and done > (s.done or done) then
		out[#out + 1] = string.format("%d more %s done (%d of %d)", done - s.done, (done - s.done) == 1 and "slot" or "slots", done, total)
	end
	local cd, ct = chainDone()
	if cd and s.chain and cd > s.chain then out[#out + 1] = string.format("%d Tier 0.5 %s (%d of %d)", cd - s.chain, (cd - s.chain) == 1 and "step" or "steps", cd, ct) end
	if (s.got or 0) > 0 then out[#out + 1] = s.got .. (s.got == 1 and " pick" or " picks") .. " got" end
	local score = BP.Moments and BP.Moments.GearScore and BP.Moments.GearScore()
	if score and s.score and s.score > 0 and score > s.score then
		out[#out + 1] = string.format("gear +%d%%", math.floor((score - s.score) / s.score * 100 + 0.5))
	end
	return out, mins
end

function J.PrintRecap()
	local lines, mins = J.Recap()
	local span = mins >= 60 and string.format("%dh %02dm", math.floor(mins / 60), mins % 60) or (mins .. " min")
	if #lines == 0 then
		BP.Print("This session (" .. span .. "): nothing new yet. Your next pick is on the tracker.")
	else
		BP.Print("This session (" .. span .. "): " .. table.concat(lines, ", ") .. ".")
	end
end

local function cheer(msg)
	if BP.Note(msg, true) and PlaySound and SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_COMPLETE then
		pcall(PlaySound, SOUNDKIT.IG_QUEST_LIST_COMPLETE)
	end
end

-- After gear changes: a slot newly done gets a line (and a sound); the last
-- one, the whole path.
function J.CheckPath()
	local plan = BP.LastPlan
	if not plan then return end
	local c = char()
	local done, total = J.PathDone(plan)
	local key = tostring(plan.target) .. ":" .. tostring(plan.spec) .. ":" .. total
	if c.pathKey ~= key then c.pathKey, c.pathDone = key, done return end -- another plan: no cheer for its count
	local before = c.pathDone or done
	c.pathDone = done
	if done <= before then return end
	if done >= total then
		cheer("|cffffd100Path complete:|r every slot of your plan is done. Optimize again with a higher target or Raids on for the next step.")
	else
		cheer(string.format("|cffffd100Path:|r %d of %d slots done. %d to go.", done, total, total - done))
	end
	if BP.RefreshHeader then BP.RefreshHeader() end
end

-- After a quest hand-in: a Tier 0.5 step done says so, and what's next.
function J.CheckChain()
	local cd, ct, chain = chainDone()
	if not cd then return end
	local c = char()
	local before = c.chainDone
	c.chainDone = cd
	if not before or cd <= before then return end
	local nx = chain.nextAt and chain.steps[chain.nextAt]
	cheer(string.format("|cffffd100Tier 0.5:|r step %d of %d done.%s", cd, ct, nx and (" Next: " .. nx.title .. ".") or " The chain is done!"))
end

-- A pick arrived (the tracker's Got it): counted for the recap.
function J.NoteGot()
	local s = J.Session()
	s.got = (s.got or 0) + 1
end

local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "QUEST_TURNED_IN" }) do pcall(ev.RegisterEvent, ev, e) end
local pathPending, chainPending = false, false
ev:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_EQUIPMENT_CHANGED" and not pathPending then
		pathPending = true
		after(1.5, function() pathPending = false; pcall(J.CheckPath) end)
	elseif event == "QUEST_TURNED_IN" and not chainPending then
		chainPending = true
		after(1.5, function() chainPending = false; pcall(J.CheckChain) end)
	end
end)
-- A new plan: its count is the baseline (no cheer for what Optimize changed).
BP.On("PLAN", function()
	local plan = BP.LastPlan
	if not plan then return end
	local c = char()
	local done, total = J.PathDone(plan)
	c.pathKey, c.pathDone = tostring(plan.target) .. ":" .. tostring(plan.spec) .. ":" .. total, done
end)
BP.On("LOGIN", function()
	after(6, function()
		pcall(J.Session)
		local c = char()
		local cd = chainDone()
		if cd and not c.chainDone then c.chainDone = cd end
	end)
end)
