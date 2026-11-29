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
--   }, ... })
-- Each watch is a movable frame (<Addon><Key>Watch, /<slash> unlock) with the buff's icon, a cooldown
-- swipe for its time left and, with max, pips that fill per stack and a border that lights up at max.
-- The Extras page gets a "Procs" section with one switch per watch (ns.ProcWatchOptions).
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
			initializeFrame = function(ab) pcall(init, ab) end,
		})
		c:SetUnit("player")
		c:SetShown(true)
		c:SetEnabled(true)
		return c
	end

	local function Quiet(ab)
		ab:ClearAllPoints()
		if ab.SetMouseClickEnabled then ab:SetMouseClickEnabled(false) end
		if ab.SetMouseMotionEnabled then ab:SetMouseMotionEnabled(false) end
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

	local function SetupNative(w)
		if w.native ~= nil or InCombatLockdown() then return end
		if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
			pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
		end
		local C = ns.UI.C
		local ok = pcall(function()
			-- the icon and its time left (the game sets the icon and runs the swipe)
			local iconHolder = CreateFrame("Frame", nil, w.frame)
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
			end)
			if w.max and w.max > 1 then
				-- pips: one bar filled stack by stack, cut into max pieces
				local pipHolder = CreateFrame("Frame", nil, w.frame)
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
				local glowHolder = CreateFrame("Frame", nil, w.frame)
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
		end)
		w.native = ok and w.iconButton ~= nil
		ns.procWatchNative = w.native
	end

	local function Update(w)
		local f = w.frame
		if not f then return end
		w.sample:SetShown(ns.unlocked)
		if ns.unlocked then f:Show() return end
		if InCombatLockdown() then return end -- shown or hidden as it was: the game fills it in
		if w.talentSeen == nil or not ns.InCombat() then w.talentSeen = Known(w.talent) end
		local on = ns.db[w.key .. "Watch"] and w.talentSeen and w.native
		f:SetShown(on and true or false)
	end

	function M:Update() for _, w in ipairs(watches) do SetupNative(w); Update(w) end end

	function M:Init()
		for _, w in ipairs(watches) do
			local point = w.key .. "Point"
			local f = CreateFrame("Frame", ns.addonName .. Cap(w.key) .. "Watch", UIParent)
			f:SetSize(SIZE, SIZE + (w.max and w.max > 1 and (GAP + PIP_H) or 0))
			f:SetFrameStrata("LOW")
			w.frame = f
			-- what you see while moving the frames
			local sample = f:CreateTexture(nil, "BACKGROUND")
			sample:SetPoint("TOP"); sample:SetSize(SIZE, SIZE)
			sample:SetTexture(w.icon or 134400); sample:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			sample:Hide()
			w.sample = sample
			ns.MakeMovable(f, point)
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
	end

	function ns.ProcWatchOptions(p, UI)
		if #watches == 0 then return end
		p:Add(UI.Section(p, p.y, "Procs") + 2)
		for _, w in ipairs(watches) do
			p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, w.key .. "Watch", "Show " .. w.name,
				(w.explain or "") .. " Drawn by the game, in combat too. Unlock frames to move it.",
				function() M:Update() end)) + 6)
		end
	end
end
