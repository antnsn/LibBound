-- LibBound ProcWatch: a buff (a proc) shown while you have it, in combat too, although Forever hides
-- buffs from addons in combat. The game draws it: a native AuraContainer (Blizzard_AuraContainer)
-- takes the buff by spell ID and writes its icon, its stacks and its time left into our frame; Lua
-- never reads the hidden values. The same trick as Lightbound's twist pips and SpellActivationOverlay.
--   Bound.InstallProcWatch(ns, { {
--     key = "maelstrom",          -- settings: <key>Watch (on, default true), <key>Point (frame position)
--     spell = 408505,             -- the buff
--     talent = 408498,            -- optional: shown only when this spell is known (IsPlayerSpell)
--     name = "Maelstrom Weapon", icon = 136048, explain = "...",
--     max = 5,                    -- optional: stack pips 1..max under the icon, and a glow at max
--     point = { "CENTER", "UIParent", "CENTER", 0, -120 },
--     art = {                     -- optional: painted art instead of the icon and pips
--       size = 64,                -- frame size
--       stages = { "Interface\\AddOns\\X\\Media\\Proc1", ... },  -- stages[n]: shown at exactly n stacks (loop wins at max)
--       loop = { file = "...", cols = 16, rows = 8, frames = 96, duration = 4 },  -- flipbook at max
--                               -- (no max: the flipbook plays the whole time the buff is up; since 49)
--       still = "...",            -- optional: the still shown while unlocked (default: the last stage)
--     },
--   }, ... })
-- Each watch is a movable frame (<Addon><Key>Watch, /<slash> unlock) with the buff's icon, a cooldown
-- swipe for its time left and, with max, pips that fill per stack and a border that lights up at max.
-- With art, the game picks the picture: one bar per stage, filled only at exactly that many stacks,
-- and the loop's flipbook plays inside the bar filled at max (<key>Art switches back to the icon).
-- A watch without max (a buff with no stacks) has one picture: the loop, playing while the buff is up.
-- A watch without max can also play a sound when the buff comes (<key>Sound, off by default; since
-- 49): the game shows our button when it hands us the buff, and OnShow fires even in combat, so the
-- sound needs no hidden value. A show that only comes from our own frame appearing (login, unlock,
-- switching the look) is not the buff coming and stays quiet.
-- /<slash> procs prints what each watch set up (since 57). The game may hand a picture's button over
-- after the setup; the art then counts from that moment.
-- The options get a "Procs" page with one switch per watch (ns.ProcWatchOptions, called by Options.lua).
-- Built out of combat only (a /reload in combat waits). If the client has no AuraContainer the
-- watches stay hidden (ns.procWatchNative == false).
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local SIZE, PIP_H, GAP = 44, 6, 3

local function Cap(s) return s:sub(1, 1):upper() .. s:sub(2) end

function lib.InstallProcWatch(ns, list)
	local watches = {}
	local M = {}
	ns.modules[#ns.modules + 1] = M
	ns.procWatches = watches

	local SetupArt
	local function Known(id)
		if not id then return true end
		local ok, k = pcall(IsPlayerSpell, id)
		return ok and not ns.IsSecret(k) and k and true or false
	end

	-- one container with one slot that only takes this buff; initializeFrame hands us the button
	local function Container(holder, w, slotKey, init)
		local c = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
		c:SetAllPoints(holder)
		c:EnableMouse(false)
		c:AddAuraSlot(slotKey, "HELPFUL", {
			sortMethod = 0, sortDirection = 0,
			candidateFilters = { includeSpellIDs = { [w.spell] = true } },
			-- Blizzard runs this through securecall, which swallows errors: init sets a flag when done
			initializeFrame = function(ab)
				local ok, err = pcall(init, ab)
				if not ok then w.initErr = tostring(err) end -- shown by /<slash> procs
			end,
		})
		c:SetUnit("player")
		-- a new frame is shown already; SetShown can be refused once the game's buttons hold secrets
		-- ("Cannot be called with secrets due to existing script handlers"), so it isn't called
		pcall(c.SetEnabled, c, true)
		return c
	end

	local function Quiet(ab)
		ab:ClearAllPoints()
		if ab.SetMouseClickEnabled then ab:SetMouseClickEnabled(false) end
		if ab.SetMouseMotionEnabled then ab:SetMouseMotionEnabled(false) end
	end

	-- the sound when a buff without stacks comes: the button's OnShow, unless one of our own frames
	-- was shown in the same moment (then the button only appeared with its parent)
	-- the game's aura buttons take no script hooks on Forever ("blocked by secret aspects"): a
	-- little frame of our own inside the button gets OnShow whenever the game shows the button
	local function OnButtonShow(ab, fn)
		local watch = CreateFrame("Frame", nil, ab)
		watch:SetSize(1, 1); watch:SetPoint("CENTER")
		watch:SetScript("OnShow", fn)
		return watch
	end

	local function Alert(w, ab)
		if w.max and w.max > 1 then return end
		OnButtonShow(ab, function()
			local t = GetTime()
			C_Timer.After(0, function()
				if w.parentShownAt == t or ns.unlocked or not ns.db[w.key .. "Sound"] then return end
				PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
			end)
		end)
	end

	local function Quieted(w, frame)
		frame:HookScript("OnShow", function() w.parentShownAt = GetTime() end)
	end

	local function Bar(ab, texture, opts, r, g, b, a)
		local sb = CreateFrame("StatusBar", nil, ab)
		sb:SetAllPoints(ab)
		sb:SetStatusBarTexture(texture)
		local tex = sb:GetStatusBarTexture()
		if tex then tex:SetVertexColor(r or 1, g or 1, b or 1, a or 1) end
		if Enum and Enum.StatusBarInterpolation then opts.interpolation = Enum.StatusBarInterpolation.Immediate end
		ab:SetApplicationBar(sb, opts)
		return sb
	end

	local function NoRange(sb)
		if sb.SetFillStyle and Enum and Enum.StatusBarFillStyle then
			sb:SetFillStyle(Enum.StatusBarFillStyle.StandardNoRangeFill)
		end
	end

	-- one picture that the game shows at exactly n stacks: a bar with min = max = n, the picture as
	-- its fill. With flip, a flipbook plays across the picture (a sheet of frames) while it shows.
	local function Stage(parent, w, n, texture, flip)
		local holder = CreateFrame("Frame", nil, parent)
		holder:SetAllPoints(parent)
		Container(holder, w, "LB_PROC_ART" .. (n or "") .. "_" .. w.key, function(ab)
			Quiet(ab); ab:SetAllPoints(holder)
			local icon = ab.GetIcon and ab:GetIcon()
			if icon then icon:Hide() end
			local tex
			if n then
				local sb = Bar(ab, texture, { minApplications = n, maxApplications = n })
				NoRange(sb)
				tex = sb:GetStatusBarTexture()
			else -- no stacks: the button itself shows with the buff, the picture on it
				tex = ab:CreateTexture(nil, "ARTWORK")
				tex:SetAllPoints(ab)
				tex:SetTexture(texture)
			end
			w.artStages[n or 1] = ab
			if not n then pcall(Alert, w, ab) end -- the sound is extra: its failure never costs the art
			if w.relayout then w.relayout() end -- handed over after the setup: switch to the art now
			if not flip then return end
			local played = pcall(function()
				local ag = tex:CreateAnimationGroup()
				local fb = ag:CreateAnimation("FlipBook")
				fb:SetFlipBookRows(flip.rows); fb:SetFlipBookColumns(flip.cols)
				fb:SetFlipBookFrames(flip.frames); fb:SetDuration(flip.duration or 4)
				ag:SetLooping("REPEAT")
				ag:Play()
				-- the game hides and shows the button with the buff: start again each time
				OnButtonShow(ab, function() if not ag:IsPlaying() then ag:Play() end end)
				w.artLoop = ag
			end)
			if not played then -- no flipbook: the first frame, still
				tex:SetTexCoord(0, 1 / flip.cols, 0, 1 / flip.rows)
			end
		end)
	end

	function SetupArt(w)
		local art = w.art
		local holder = CreateFrame("Frame", nil, w.frame)
		holder:SetPoint("TOP"); holder:SetSize(art.size or SIZE, art.size or SIZE)
		w.artHolder = holder
		Quieted(w, holder)
		w.artStages = {}
		if art.loop and not (w.max and w.max > 1) then -- no stacks: the loop while the buff is up
			Stage(holder, w, nil, art.loop.file, art.loop)
			return
		end
		local loopAt = art.loop and w.max
		for n, file in ipairs(art.stages or {}) do
			if n ~= loopAt then Stage(holder, w, n, file) end -- the loop replaces a still at max
		end
		if loopAt then Stage(holder, w, loopAt, art.loop.file, art.loop) end
	end

	local function SetupNative(w)
		if w.native ~= nil or InCombatLockdown() then return end
		if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
			pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
		end
		local C = ns.UI.C
		local ok, nerr = pcall(function()
			-- the classic look: the game's icon, pips and glow
			local classic = CreateFrame("Frame", nil, w.frame)
			classic:SetAllPoints(w.frame)
			w.classic = classic
			Quieted(w, classic)
			-- the icon and its time left (the game sets the icon and runs the swipe)
			local iconHolder = CreateFrame("Frame", nil, classic)
			iconHolder:SetPoint("TOP"); iconHolder:SetSize(SIZE, SIZE)
			Container(iconHolder, w, "LB_PROC_" .. w.key, function(ab)
				Quiet(ab); ab:SetAllPoints(iconHolder)
				local icon = ab.GetIcon and ab:GetIcon()
				if icon then
					icon:ClearAllPoints(); icon:SetAllPoints(ab); icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); icon:Show()
				end
				local cd = CreateFrame("Cooldown", nil, ab, "CooldownFrameTemplate")
				cd:SetAllPoints(ab)
				if cd.SetDrawEdge then cd:SetDrawEdge(false) end
				if ab.SetDurationCooldown then ab:SetDurationCooldown(cd) end
				w.iconButton = ab
				pcall(Alert, w, ab)
			end)
			if w.max and w.max > 1 then
				-- pips: one bar filled stack by stack, cut into max pieces
				local pipHolder = CreateFrame("Frame", nil, classic)
				pipHolder:SetPoint("TOP", iconHolder, "BOTTOM", 0, -GAP)
				pipHolder:SetSize(SIZE, PIP_H)
				Container(pipHolder, w, "LB_PROC_PIPS_" .. w.key, function(ab)
					Quiet(ab); ab:SetAllPoints(pipHolder)
					local icon = ab.GetIcon and ab:GetIcon()
					if icon then icon:Hide() end
					local acc = C.accent
					Bar(ab, "Interface\\Buttons\\WHITE8x8", { maxApplications = w.max }, acc[1], acc[2], acc[3], 1)
					local top = CreateFrame("Frame", nil, ab)
					top:SetAllPoints(ab); top:SetFrameLevel(ab:GetFrameLevel() + 5)
					local seg = (SIZE - (w.max - 1)) / w.max
					for i = 1, w.max - 1 do
						local gap = top:CreateTexture(nil, "OVERLAY")
						gap:SetColorTexture(0, 0, 0, 1)
						gap:SetSize(1, PIP_H)
						gap:SetPoint("LEFT", ab, "LEFT", i * seg + (i - 1), 0)
					end
					w.pips = ab
				end)
				-- the glow: a border that only fills at exactly max stacks
				local glowHolder = CreateFrame("Frame", nil, classic)
				glowHolder:SetPoint("CENTER", iconHolder); glowHolder:SetSize(SIZE + 14, SIZE + 14)
				glowHolder:SetFrameLevel(iconHolder:GetFrameLevel() + 8)
				Container(glowHolder, w, "LB_PROC_FULL_" .. w.key, function(ab)
					Quiet(ab); ab:SetAllPoints(glowHolder)
					local icon = ab.GetIcon and ab:GetIcon()
					if icon then icon:Hide() end
					local sb = Bar(ab, "Interface\\Buttons\\UI-ActionButton-Border",
						{ minApplications = w.max, maxApplications = w.max }, 1, 0.85, 0.3, 1)
					if sb.SetFillStyle and Enum and Enum.StatusBarFillStyle then
						sb:SetFillStyle(Enum.StatusBarFillStyle.StandardNoRangeFill)
					end
					local tex = sb:GetStatusBarTexture()
					if tex then tex:SetBlendMode("ADD") end
					w.glow = ab
				end)
			end
			-- the pictures count only when every stage got its button; a failed or partial setup
			-- hides them and keeps the plain icon working
			if w.art then
				local want, loopAt = 0, w.art.loop and w.max
				if w.art.loop and not (w.max and w.max > 1) then
					want = 1
				else
					for n = 1, #(w.art.stages or {}) do if n ~= loopAt then want = want + 1 end end
					if loopAt then want = want + 1 end
				end
				local done, serr = pcall(SetupArt, w)
				w.setupErr = not done and tostring(serr) or nil
				local got = 0
				for _ in pairs(w.artStages or {}) do got = got + 1 end
				w.artWant, w.artDone = want, done
				w.artOK = done and got == want and want > 0
				if not done and w.artHolder then w.artHolder:Hide() end
			end
		end)
		w.nativeErr = not ok and tostring(nerr) or nil
		w.native = ok and w.iconButton ~= nil
		ns.procWatchNative = w.native
	end

	local function CountStages(w)
		local got = 0
		for _ in pairs(w.artStages or {}) do got = got + 1 end
		return got
	end
	-- the game may hand over a picture's button later than the setup (when the buff first comes):
	-- the art counts from then on
	local function CheckArt(w)
		if w.artOK or not w.artDone or not w.artWant or w.artWant == 0 then return end
		if CountStages(w) == w.artWant then
			w.artOK = true
			if w.artHolder then w.artHolder:Show() end
		end
	end
	local function UseArt(w) CheckArt(w); return w.artOK and ns.db[w.key .. "Art"] ~= false end
	-- set up but its button not handed over yet: the art waits (shown, so the game can fill it)
	-- and the plain icon stays until it comes
	local function ArtPending(w)
		return not w.artOK and w.artDone and (w.artWant or 0) > 0 and ns.db[w.key .. "Art"] ~= false
	end

	local function Layout(w)
		local f, art = w.frame, UseArt(w)
		local pending = ArtPending(w)
		local size = (art or pending) and (w.art.size or SIZE) or SIZE
		f:SetSize(size, size + ((not art and w.max and w.max > 1) and (GAP + PIP_H) or 0))
		w.sample:SetSize(size, size)
		local look = art or pending
		w.sample:SetTexture(look and (w.art.still or (w.art.stages and w.art.stages[#w.art.stages])) or w.icon or 134400)
		if look then w.sample:SetTexCoord(0, 1, 0, 1) else w.sample:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
		if w.classic then w.classic:SetShown(not art) end
		if w.artHolder then w.artHolder:SetShown(look and true or false) end
	end

	local function Update(w)
		local f = w.frame
		if not f then return end
		if not InCombatLockdown() then Layout(w) end
		w.sample:SetShown(ns.unlocked)
		if ns.unlocked then f:Show() return end
		if InCombatLockdown() then return end -- shown or hidden as it was: the game fills it in
		if w.talentSeen == nil or not ns.InCombat() then w.talentSeen = Known(w.talent) end
		local on = ns.db[w.key .. "Watch"] and w.talentSeen and w.native
		f:SetShown(on and true or false)
	end

	function M:Update() for _, w in ipairs(watches) do SetupNative(w); Update(w) end end

	-- /<slash> procs: what each watch set up, for a bug report
	function ns.ProcReport()
		for _, w in ipairs(watches) do
			ns.Print(("%s: native %s, art %s (%d of %d pictures), painted %s, talent %s"):format(w.key,
				tostring(w.native), tostring(w.artOK), CountStages(w), w.artWant or 0,
				tostring(ns.db[w.key .. "Art"] ~= false), tostring(w.talentSeen)))
			for _, k in ipairs({ "nativeErr", "setupErr", "initErr" }) do
				if w[k] then ns.Print("  " .. k .. ": " .. w[k]) end
			end
		end
	end

	function M:Init()
		for _, w in ipairs(watches) do
			-- out of combat only: the frames that hold the game's aura buttons can't be shown or hidden in
			-- combat. Art handed over in a fight therefore sits over the plain icon until that fight ends
			-- (once per session at most); the next Update after combat switches to the art alone.
			w.relayout = function() if not InCombatLockdown() and w.frame then Layout(w) end end
			local point = w.key .. "Point"
			local f = CreateFrame("Frame", ns.addonName .. Cap(w.key) .. "Watch", UIParent)
			f:SetSize(SIZE, SIZE + (w.max and w.max > 1 and (GAP + PIP_H) or 0))
			f:SetFrameStrata("LOW")
			w.frame = f
			Quieted(w, f)
			-- what you see while moving the frames
			local sample = f:CreateTexture(nil, "BACKGROUND")
			sample:SetPoint("TOP"); sample:SetSize(SIZE, SIZE)
			sample:SetTexture(w.icon or 134400); sample:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			sample:Hide()
			w.sample = sample
			ns.MakeMovable(f, point, true)
			ns.ApplyPoint(f, point)
			f:Hide()
		end
		local ev = CreateFrame("Frame")
		for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE" }) do
			pcall(ev.RegisterEvent, ev, e)
		end
		ev:SetScript("OnEvent", function() M:Update() end)
		M:Update()
	end

	-- in the addon's defaults (filled into the saved settings at load), so Reset positions knows them
	for _, w in ipairs(list or {}) do
		watches[#watches + 1] = w
		ns.defaults[w.key .. "Watch"] = true
		ns.defaults[w.key .. "Point"] = w.point or { "CENTER", "UIParent", "CENTER", 0, -120 }
		if w.art then ns.defaults[w.key .. "Art"] = true end
		if not (w.max and w.max > 1) then ns.defaults[w.key .. "Sound"] = false end
	end

	function ns.ProcWatchOptions(p, UI)
		if #watches == 0 then return end
		for _, w in ipairs(watches) do
			p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, w.key .. "Watch", "Show " .. w.name,
				w.explain or "",
				function() M:Update() end)) + 6)
			if w.art then
				p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, w.key .. "Art", "Painted " .. w.name,
					w.art.explain or "Painted art instead of the game's icon and pips. Untick for the plain icon.",
					function() M:Update() end)) + 6)
			end
			if not (w.max and w.max > 1) then
				p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, w.key .. "Sound", "Sound when " .. w.name .. " comes",
					"A warning sound when the game hands you the buff, in combat too.")) + 6)
			end
		end
	end
end
