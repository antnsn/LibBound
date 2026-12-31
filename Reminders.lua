-- LibBound reminders (since 98): when each buff reminder shows, and how early its warning comes.
-- Every buff timer (ns.MakeBuffTimer) and every card an addon adds here gets the choice "Show when":
--   Always (default), Only in a group (party or raid), Hide in raid (alone and in a party).
-- While the choice says no, the reminder is quiet: no card, no warning, and the buff key casts it
-- neither on you (in a fight neither) nor, for a group buff with a key (BuffKey.lua), on the group.
--   ns.AddReminder(key, label, opts)  a row for a card that is not a buff timer (timers add their
--                      own). Setting <key>When: "always", "group" or "noraid". opts (optional):
--                      get, set, choices: a row on a setting of the addon's own (then no <key>When);
--                      choices is the list of values it offers. shared: listed after the addon's own.
--   ns.ShowWhen(key)   may this reminder show now? An answer the game hides counts as yes.
--   ns.RemindersPage   the options page "Reminders": a row per reminder. Below them a "Warn with time
--                      left" slider (<key>Minutes) for each buff timer with cfg.warnTime = { min, max,
--                      step } in minutes; they get a page of their own ("Warning time") when they don't fit.
-- Joining or leaving a group, or a party becoming a raid, updates every module at once.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local LABEL = { always = "Always", group = "Only in a group", noraid = "Hide in raid" }
local CHOICES = { "always", "group", "noraid" }
local PAGE_ROOM = 480 -- px of the 494 a page may fill

-- true, false, or nil when the game won't say
local function Ask(fn)
	local ok, v = pcall(fn)
	if not ok or lib.IsSecret(v) then return nil end
	return v and true or false
end

function lib.InstallReminders(ns)
	local list = {}
	ns.reminders = list

	function ns.AddReminder(key, label, opts)
		opts = opts or {}
		if not opts.get and ns.defaults[key .. "When"] == nil then ns.defaults[key .. "When"] = "always" end
		local r = { key = key, label = label, shared = opts.shared, warnTime = opts.warnTime,
			choices = opts.choices or CHOICES,
			get = opts.get or function() return ns.db[key .. "When"] end,
			set = opts.set or function(v) ns.db[key .. "When"] = v end }
		list[#list + 1] = r
		return r
	end

	function ns.ShowWhen(key)
		local when = ns.db and ns.db[key .. "When"]
		if when == "group" then return Ask(IsInGroup) ~= false end
		if when == "noraid" then return Ask(IsInRaid) ~= true end
		return true
	end

	local last
	local roster = CreateFrame("Frame")
	roster:RegisterEvent("GROUP_ROSTER_UPDATE")
	roster:SetScript("OnEvent", function()
		if not ns.modulesReady then return end
		local now = tostring(Ask(IsInGroup)) .. tostring(Ask(IsInRaid))
		if now == last then return end -- the event comes often in a raid
		last = now
		for _, m in ipairs(ns.modules) do ns.Guard(m, "Update") end -- Update only: this can come in a fight
	end)

	function ns.RemindersPage(UI)
		local own, shared, timed = {}, {}, {}
		for _, r in ipairs(list) do
			local to = r.shared and shared or own
			to[#to + 1] = r
			if r.warnTime then timed[#timed + 1] = r end
		end
		for _, r in ipairs(shared) do own[#own + 1] = r end

		local p = UI.NewPage("Reminders", "When each reminder may show: alone, in a party, in a raid.")
		p:Add(UI.Section(p, p.y, "Show when") + 4)
		for _, r in ipairs(own) do
			local names, valueOf = {}, {}
			for _, v in ipairs(r.choices) do names[#names + 1] = LABEL[v]; valueOf[LABEL[v]] = v end
			p:Add(select(2, UI.Cycle(p, p.y, r.label, names,
				function() return LABEL[r.get()] or LABEL.always end,
				function(n) r.set(valueOf[n]) end)))
		end
		p:Add(UI.Note(p, p.y, "Otherwise it stays quiet: no card, no warning, and the buff key skips it.") + 6)

		if #timed == 0 then return end
		if -p.y + 28 + #timed * 54 + 24 > PAGE_ROOM then
			p = UI.NewPage("Warning time", "How long before a buff runs out its card and warning come.")
		end
		p:Add(UI.Section(p, p.y, "Warn with time left") + 2)
		for _, r in ipairs(timed) do
			local w = r.warnTime
			p:Add(select(2, UI.Slider(p, p.y, r.label, r.key .. "Minutes", w.min, w.max, w.step, " min")) + 8)
		end
		p:Add(UI.Note(p, p.y, "0.5 min is 30 seconds. For no warning at all, turn off Show for that buff."))
	end
end
