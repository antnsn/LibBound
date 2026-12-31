-- LibBound buff timers: a card that warns before a long buff runs out, with a countdown, and (when
-- "keep following" is on) a "has run out" card with one rebuff reminder, out of combat and alive.
-- Taken from Lightbound's WellRested.lua. Every Bound addon gets Well-Rested, Well Fed and Camp
-- Benefits (Forever's campfire buff, spell 1229741, since MINOR 41); class
-- addons add their own self-buffs with ns.MakeBuffTimer(cfg):
--   key       settings prefix: <key>, <key>Minutes, <key>Sound, <key>Icon, <key>Keep
--   point     settings key of the card's position
--   frameName the card's global name
--   label     shown on the card and in chat
--   names     list of buff names, or a function returning one (several ranks, a choice of spell)
--   spellID   optional: its localized name is looked for too
--   icon      card icon until the buff's own icon is known
--   sayGone   say "<label> is gone" when it drops (when not following it)
--   cast      optional function -> spell name to cast when the card is clicked (out of combat)
--   explain   optional plain-word tooltip text
--   goneText  status text when it is missing (default "Buff has run out"), or a function returning it
--   active    optional function -> false to hide the timer entirely (spell not known yet)
--   castIDs   optional spell IDs: casting one restarts the timer. Buffs can't be read in combat on
--             Forever, so this is how a buff cast mid-fight is seen. Since 97 castIDs and keyIDs may
--             also be a function returning the list (Stormbound: only the shield that is tracked)
--   keyIDs    optional spell IDs (since 97), for a buff that can also go on someone else (Power Word:
--             Fortitude): a cast of one counts only within a second of a cast the buff key sent in
--             combat (ns.buffKeyCastAt), where the key casts it on you. Any other cast of it may be
--             on another player.
--   duration  seconds a cast lasts until the buff has been seen once (its real duration wins)
--   combat    optional (since 97): false keeps a timer with a cast out of the buff key's combat
--             casts (BuffKey.lua). Every other timer with a cast, turned on and learned, is in them.
--   ready     optional function -> false to keep the card from glowing (not enough rage yet)
--   art       optional (since 54): a painting, { size = 56, file = still, loop = { file, cols, rows,
--             frames, duration } }. The player then picks the look (<key>Look): "card" (the card,
--             default), "icon" (the game's icon alone, lit while it can be cast) or "painted" (the
--             painting alone, moving while it can be cast). Icon and painting share their own frame
--             (<frameName>Icon, position battleShoutIconPoint for battleShoutPoint) with the status under it.
--             ns.BuffLookOption(p, UI, key) adds the choice to an options page.
--   warnTime  optional (since 98): { min, max, step } in minutes: a "Warn with time left" slider for
--             <key>Minutes on the Reminders page; a saved value outside it moves to its nearest end
--   shared    LibBound's own timers: listed after the addon's on the Reminders page (since 98)
-- Setting <key>When (since 98, Reminders.lua, every timer): "always", "group" (party or raid) or
-- "noraid". While it says no: no card, no warning, no "is gone", no buff key cast.
-- Shared settings quietMounted and quietResting (since 55): every buff card and its warnings wait
-- while you ride, or while you are in a city or inn (resting); the group card too (BuffKey.lua).
-- ns.BuffsAway() says whether that is now.
-- The card's two looks (Card.lua, since 63): the countdown is INFO (nothing to do yet), the "has run
-- out" card ACTION (rebuff now); the unlocked sample shows as INFO. card:SetUrgent is set here.
-- Setting <key>Combat ("only in combat"): the card and its warnings only while in combat, for a
-- buff that is cast in the fight (Battle Shout). Off or unset: out of combat as usual.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local function FormatTime(s)
	s = math.max(0, math.floor(s))
	return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end
lib.FormatTime = FormatTime

-- the icon or painting alone (a buff timer with art): the same methods as a card, so the timer
-- drives either. look() says which: "icon" (the game's icon, a lit border while it glows) or
-- "painted" (the painting; its flipbook plays while it glows, the still otherwise).
function lib.MakeLookFrame(name, art, look)
	local S = art.size or 56
	local c = CreateFrame("Frame", name, UIParent)
	c:SetSize(S, S); c:SetFrameStrata("LOW"); c:Hide()
	local isz = math.floor(S * 0.75)
	local icon = c:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER"); icon:SetSize(isz, isz); icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local border = c:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border"); border:SetBlendMode("ADD")
	border:SetVertexColor(1, 0.85, 0.3, 1); border:SetPoint("CENTER"); border:SetSize(isz * 1.8, isz * 1.8)
	local paint = c:CreateTexture(nil, "ARTWORK")
	paint:SetAllPoints(); paint:SetTexture(art.file)
	local loop
	if art.loop then
		local l = art.loop
		local ok = pcall(function()
			local ag = paint:CreateAnimationGroup()
			local fb = ag:CreateAnimation("FlipBook")
			fb:SetFlipBookRows(l.rows); fb:SetFlipBookColumns(l.cols)
			fb:SetFlipBookFrames(l.frames); fb:SetDuration(l.duration or 4)
			ag:SetLooping("REPEAT")
			loop = ag
		end)
		if not ok then loop = nil end
	end
	local status = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	status:SetPoint("TOP", c, "BOTTOM", 0, -1)
	status:SetShadowColor(0, 0, 0, 1); status:SetShadowOffset(1, -1)
	local faded, glowing = false, false
	-- the sheet only while its flipbook plays (a sheet without one shows every frame at once)
	local function Animate(on)
		if on and loop then
			if loop:IsPlaying() then return end
			paint:SetTexture(art.loop.file); loop:Play()
			if loop:IsPlaying() then return end
		end
		if loop then loop:Stop() end
		paint:SetTexture(art.file)
	end
	local function Draw()
		local painted = look() == "painted"
		icon:SetShown(not painted); paint:SetShown(painted)
		icon:SetDesaturated(faded)
		border:SetShown(not painted and glowing)
		-- the painting moves while it can be cast (also when the buff is missing: that is the call
		-- to act), and stands still and grey only when it is missing and can't be cast yet
		paint:SetDesaturated(faded and not glowing)
		Animate(painted and glowing and c:IsShown())
	end
	function c:SetIcon(t) icon:SetTexture(t) end
	function c:SetTitle() end
	function c:SetStatus(t, urgent)
		status:SetText(t or "")
		if urgent then status:SetTextColor(1, 0.35, 0.3) else status:SetTextColor(1, 0.93, 0.8) end
	end
	function c:SetFaded(on) faded = on and true or false; Draw() end
	function c:Glow(on) glowing = on and true or false; Draw() end
	function c:SetUrgent() end -- the card's ACTION/INFO look: the icon and painting have their own (glow)
	c:SetScript("OnShow", Draw)
	c:SetScript("OnHide", function() Animate(false) end)
	c.icon, c.paint, c.border, c.statusText, c.loop = icon, paint, border, status, function() return loop end
	return c
end

function lib.InstallBuffTimers(ns)
	local timers = {}
	local order = {} -- the timers as they were made: the order of the buff key's combat casts
	ns.buffTimerList = order

	-- riding or in town: buff reminders wait (the player's choice; both off by default)
	function ns.BuffsAway()
		local db = ns.db
		if not db then return false end
		if db.quietMounted and IsMounted then
			local ok, m = pcall(IsMounted)
			if ok and not lib.IsSecret(m) and m then return true end
		end
		if db.quietResting and IsResting then
			local ok, r = pcall(IsResting)
			if ok and not lib.IsSecret(r) and r then return true end
		end
		return false
	end

	function ns.MakeBuffTimer(cfg)
		local M = {}
		ns.modules[#ns.modules + 1] = M
		timers[cfg.key] = M
		order[#order + 1] = M
		local key = cfg.key
		ns.AddReminder(key, cfg.label, { shared = cfg.shared, warnTime = cfg.warnTime })
		local card, overlay
		local compact, compactOverlay -- the icon or painting alone (cfg.art)
		-- the icon frame's position: <point minus "Point">IconPoint (ends in Point: Reset positions knows it)
		local iconPoint = cfg.point:gsub("Point$", "") .. "IconPoint"
		if cfg.art then
			local d = ns.defaults
			if d[key .. "Look"] == nil then d[key .. "Look"] = "card" end
			local p = d[cfg.point]
			if d[iconPoint] == nil then
				d[iconPoint] = type(p) == "table" and { unpack(p) } or { "CENTER", "UIParent", "CENTER", 0, 0 }
			end
		end
		local expires, warned, buffIcon, had = nil, false, nil, false
		local missing, reminded = false, false
		local goneLater = false -- a "is gone" that came while riding or in town (quietMounted, quietResting)
		local quietUntil = 0 -- right after login or zoning the aura list may not be filled in yet
		local mode
		local lastDuration = cfg.duration
		local IsSecret = lib.IsSecret

		local function Names()
			local n = cfg.names
			if type(n) == "function" then n = n() end
			n = n or {}
			if cfg.spellID then
				local s = ns.SpellName(cfg.spellID)
				if s then n = { s, unpack(n) } end
			end
			return n
		end
		-- in use now: learned, and its Show when choice allows it
		local function Active() return (not cfg.active or cfg.active()) and ns.ShowWhen(key) end
		local function CombatOnly() return ns.db[key .. "Combat"] and true or false end
		local function Quiet() return (CombatOnly() and not ns.InCombat()) or ns.BuffsAway() end
		-- an error or an answer it can't read counts as ready: the glow then shows, as before
		local function Ready()
			if not cfg.ready then return true end
			local ok, r = pcall(cfg.ready)
			return not ok or IsSecret(r) or r ~= false
		end
		local function GoneText()
			local g = cfg.goneText
			if type(g) == "function" then g = g() end
			return g or "Buff has run out"
		end

		local function Notify(text)
			local msg = ("|T%d:24|t %s"):format(buffIcon or cfg.icon, text)
			if RaidNotice_AddMessage and RaidWarningFrame then
				RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] or { r = 1, g = 0.5, b = 0 })
			end
			ns.Print(msg)
			if ns.db[key .. "Sound"] then PlaySound(SOUNDKIT.RAID_WARNING, "Master") end
		end
		local function NotifyLeft(secondsLeft)
			if secondsLeft < 60 then -- a short buff (Battle Shout warns at 30 s): seconds, not "1 min"
				Notify(("%s: %d sec left"):format(cfg.label, math.max(1, math.floor(secondsLeft + 0.5))))
				return
			end
			local mins = math.max(1, math.floor(secondsLeft / 60 + 0.5))
			Notify(("%s: %d min left"):format(cfg.label, mins))
		end

		local function SyncOverlay()
			if InCombatLockdown() then return end
			local spell = (mode == "countdown" or mode == "gone") and cfg.cast and cfg.cast() or nil
			if overlay then overlay:Sync(spell, "player", cfg.explain) end
			if compactOverlay then compactOverlay:Sync(spell, "player", cfg.explain) end
		end

		local function Look()
			if not compact then return "card" end
			local l = ns.db[key .. "Look"]
			if l == "icon" or l == "painted" then return l end
			return "card"
		end
		local function View() return Look() == "card" and card or compact end
		-- what the card shows goes to the icon frame too, so a switch of look shows the same
		local function SetIcon(t) card:SetIcon(t); if compact then compact:SetIcon(t) end end
		local function SetStatus(t, u) card:SetStatus(t, u); if compact then compact:SetStatus(t, u) end end
		local function SetFaded(on) card:SetFaded(on); if compact then compact:SetFaded(on) end end
		local function SetUrgent(on) card:SetUrgent(on); if compact then compact:SetUrgent(on) end end

		local shownLook
		local function SetMode(m)
			local look = Look()
			-- the overlay follows even when the look stays (combat hid it; the armor choice changed)
			if m == mode and look == shownLook then
				if m and m ~= "unlocked" then View():Glow(Ready()) end -- rage comes and goes
				SyncOverlay()
				return
			end
			mode, shownLook = m, look
			local v = View()
			local other = v == card and compact or (v ~= card and card) or nil
			if other then other:Glow(false); other:Hide() end
			if m then v:Show(); v:Glow(m ~= "unlocked" and Ready()) else v:Glow(false); v:Hide() end
			SyncOverlay()
		end

		local function Following() return ns.db[key] and ns.db[key .. "Keep"] and Active() end

		local function Remind()
			if CombatOnly() or ns.BuffsAway() then return end -- the card in the fight is the reminder; riding or in town: later
			if reminded or not missing or not Following() or GetTime() < quietUntil then return end
			if ns.InCombat() or UnitIsDeadOrGhost("player") then return end
			reminded = true
			Notify(cfg.label .. " is gone, rebuff")
		end

		local function UpdateCard()
			if not card then return end
			local db = ns.db
			SetIcon(buffIcon or cfg.icon)
			if ns.unlocked then
				SetMode("unlocked"); SetFaded(false); SetUrgent(false); SetStatus("5:00 left")
				return
			end
			local left = expires and (expires - GetTime())
			if not Active() or Quiet() then
				SetMode(nil)
			elseif db[key] and db[key .. "Icon"] and warned and left and left > 0 then
				SetMode("countdown"); SetFaded(false); SetUrgent(false); SetStatus(FormatTime(left) .. " left")
			elseif Following() and missing and not expires and GetTime() >= quietUntil then
				SetMode("gone"); SetFaded(true); SetUrgent(true); SetStatus(GoneText(), true)
			else
				SetMode(nil)
			end
		end

		local function Check()
			local db = ns.db
			if not db[key] or not expires then Remind(); UpdateCard() return end
			local left = expires - GetTime()
			local limit = db[key .. "Minutes"] * 60
			if left <= 0 then
				expires, warned, missing = nil, false, true
			elseif left > limit + 5 then
				warned = false -- refreshed (or the limit was raised): arm again
			elseif not warned and Active() and not Quiet() then -- a timer not in use (or quiet) stays silent too
				warned = true
				NotifyLeft(left)
			end
			Remind()
			UpdateCard()
		end

		function M:Update()
			if not card then return end
			if cfg.title then card:SetTitle(type(cfg.title) == "function" and cfg.title() or cfg.title) end
			local buffs, hidden = ns.ReadPlayerBuffs()
			local b
			for _, n in ipairs(Names()) do b = b or buffs[n] end
			if b then
				had, missing, reminded, goneLater = true, false, false, false
				if b.expires and b.expires > 0 then expires = b.expires end
				if b.icon then buffIcon = b.icon end
				if b.duration and b.duration > 0 then lastDuration = b.duration end
			elseif not hidden and GetTime() >= quietUntil then
				if had and cfg.sayGone and Active() and ns.db[key] and not ns.db[key .. "Keep"] and not UnitIsDeadOrGhost("player") then
					if ns.BuffsAway() then goneLater = true -- riding or in town: say it when that ends
					elseif not Quiet() then Notify(cfg.label .. " is gone") end
				end
				had, expires, warned, missing = false, nil, false, true
			end
			if goneLater and not ns.BuffsAway() then
				goneLater = false
				-- the same conditions as when it came: still wanted, not followed by Keep, alive
				if missing and Active() and not Quiet() and ns.db[key] and not ns.db[key .. "Keep"] and not UnitIsDeadOrGhost("player") then
					Notify(cfg.label .. " is gone")
				end
			end
			Check()
		end

		-- a cast of the buff (castIDs): up again for its duration, even when buffs can't be read.
		-- keyIDs count only right after a press of the buff key in combat (BuffKey.lua: on you).
		-- The window is shorter than the global cooldown, so a second cast (by hand, on someone else)
		-- can't fall inside it, and a press is used up by the cast it is matched with.
		local KEY_WINDOW = 1 -- seconds from the key's cast being sent to its success
		-- castIDs and keyIDs: a list, or a function returning one (which buff is tracked is a setting)
		local function IDs(v)
			if type(v) == "function" then
				local ok, list = pcall(v)
				v = ok and list or nil
			end
			return type(v) == "table" and v or {}
		end
		local function Cast(spellID)
			if IsSecret(spellID) or type(spellID) ~= "number" or not lastDuration then return end
			local byKey = ns.buffKeyCastAt and GetTime() - ns.buffKeyCastAt <= KEY_WINDOW
			for n, list in ipairs({ IDs(cfg.castIDs), byKey and IDs(cfg.keyIDs) or {} }) do
				for _, id in ipairs(list) do
					if id == spellID then
						if n == 2 then ns.buffKeyCastAt = nil end -- one press, one cast
						had, missing, reminded, warned = true, false, false, false
						expires = GetTime() + lastDuration
						Check()
						return
					end
				end
			end
		end

		-- for the buff key's combat casts (BuffKey.lua): the spell to cast on you, whether the buff
		-- is missing or inside its warning time, and whether it only ever goes on you; nil when the
		-- timer is off, not learned, has no cast, or opted out (cfg.combat = false)
		function M.CombatCast()
			if cfg.combat == false or not cfg.cast or not ns.db[key] or not Active() then return nil end
			local spell = cfg.cast()
			if type(spell) ~= "string" or spell == "" then return nil end
			local left = expires and (expires - GetTime())
			local wanted = missing or (left ~= nil and left <= (tonumber(ns.db[key .. "Minutes"]) or 0) * 60)
			return spell, wanted and true or false, #IDs(cfg.keyIDs) == 0
		end

		function M:Init()
			local w = cfg.warnTime
			if w then -- set by hand, or from before there was a slider
				local v = tonumber(ns.db[key .. "Minutes"]) or ns.defaults[key .. "Minutes"] or w.min
				ns.db[key .. "Minutes"] = math.max(w.min, math.min(w.max, math.floor(v / w.step + 0.5) * w.step))
			end
			local f = CreateFrame("Frame")
			for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SPELLS_CHANGED" }) do
				f:RegisterEvent(e)
			end
			-- getting on or off a mount, entering or leaving a city or inn (quietMounted, quietResting)
			pcall(f.RegisterEvent, f, "PLAYER_MOUNT_DISPLAY_CHANGED")
			pcall(f.RegisterEvent, f, "PLAYER_UPDATE_RESTING")
			f:RegisterUnitEvent("UNIT_AURA", "player")
			if cfg.castIDs or cfg.keyIDs then f:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player") end
			if cfg.ready then f:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player") end
			f:RegisterEvent("PLAYER_UNGHOST"); f:RegisterEvent("PLAYER_ALIVE")
			f:SetScript("OnEvent", function(_, event, _, _, spellID)
				if event == "UNIT_SPELLCAST_SUCCEEDED" then Cast(spellID) return end
				if event == "UNIT_POWER_FREQUENT" then UpdateCard() return end
				if event == "PLAYER_MOUNT_DISPLAY_CHANGED" then C_Timer.After(0.3, function() M:Update() end) end -- IsMounted can lag
				if event == "PLAYER_ENTERING_WORLD" then
					quietUntil = GetTime() + 5
					C_Timer.After(5.5, function() M:Update() end)
				end
				M:Update()
			end)
			card = ns.MakeCard(cfg.frameName)
			card:SetIcon(cfg.icon)
			card:SetTitle(cfg.label)
			if cfg.explain then card:SetExplain(cfg.explain) end
			ns.MakeMovable(card, cfg.point)
			ns.ApplyPoint(card, cfg.point)
			if cfg.cast then overlay = ns.CastOverlay(card) end
			if cfg.art then
				compact = lib.MakeLookFrame(cfg.frameName .. "Icon", cfg.art, Look)
				lib.MakeDismissable(ns, compact)
				ns.MakeMovable(compact, iconPoint)
				ns.ApplyPoint(compact, iconPoint)
				if cfg.cast then compactOverlay = ns.CastOverlay(compact) end
			end
			-- once a second while the card or the icon frame shows (the countdown)
			local acc = 0
			local function Tick(_, elapsed)
				acc = acc + elapsed
				if acc >= 1 then acc = 0; Check() end
			end
			card:SetScript("OnUpdate", Tick)
			if compact then compact:SetScript("OnUpdate", Tick) end
			C_Timer.NewTicker(5, Check)
			quietUntil = GetTime() + 5
			C_Timer.After(5.5, function() M:Update() end)
			M:Update()
		end

		M.Test = function() NotifyLeft(ns.db[key .. "Minutes"] * 60) end
		M.Card = function() return card end
		M.Compact = function() return compact end
		M.View = function() return View() end
		M.Overlay = function() return overlay end
		M.Mode = function() return mode end
		return M
	end

	function ns.UpdateBuffTimers() for _, t in pairs(timers) do t:Update() end end

	-- the look of a timer with art: Card, Default (the game's icon) or Painted
	function ns.BuffLookOption(p, UI, key)
		local LOOKS = { { "card", "Card" }, { "icon", "Default" }, { "painted", "Painted" } }
		local names, keyOf, nameOf = {}, {}, {}
		for _, l in ipairs(LOOKS) do names[#names + 1] = l[2]; keyOf[l[2]] = l[1]; nameOf[l[1]] = l[2] end
		local about = {
			card = "The card, with the buff's name and time.",
			icon = "The game's icon alone, lit while you can cast it; the time under it.",
			painted = "The painting alone, moving while you can cast it; the time under it.",
		}
		local function Current() return nameOf[ns.db[key .. "Look"]] and ns.db[key .. "Look"] or "card" end
		p:Add(select(2, UI.Cycle(p, p.y, "Look", names,
			function() return nameOf[Current()] end,
			function(n) ns.db[key .. "Look"] = keyOf[n]; if timers[key] then timers[key]:Update() end end,
			function() return about[Current()] end)) + 6)
	end
	function ns.TestBuffTimer(key) if timers[key] then timers[key].Test() end end
	ns.buffTimers = timers

	local name = ns.addonName
	ns.MakeBuffTimer({ key = "wellRested", shared = true, names = { "Well-Rested" }, spellID = 429959, icon = 132802, label = "Well-Rested",
		point = "wrPoint", frameName = name .. "WellRestedFrame",
		explain = "Sleeping in a Cozy Sleeping Bag gives Well-Rested: more experience for a while." })
	ns.MakeBuffTimer({ key = "wellFed", shared = true, names = { "Well Fed" }, icon = 136000, sayGone = true, label = "Well Fed",
		point = "wfPoint", frameName = name .. "WellFedFrame",
		explain = "Eating buff food gives Well Fed: better stats, and on Forever more experience too." })
	if ns.cfg.camp ~= false then -- NewAddon { camp = false }: no Camp Benefits at all
		ns.MakeBuffTimer({ key = "camp", shared = true, names = { "Camp Benefits" }, spellID = 1229741, icon = 135805, sayGone = true,
			label = "Camp Benefits", point = "cpPoint", frameName = name .. "CampFrame",
			explain = "Sitting or crafting by a campfire for a minute gives Camp Benefits: the bonuses of the camp features around it." })
	end
end

lib.installing = nil -- the last file of the embed: this copy is in
