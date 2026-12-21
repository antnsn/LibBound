-- LibBound ReactiveWatch: abilities that light up when something happens (Revenge after you block,
-- dodge or parry; Overpower after the target dodges; Execute below 20% health), shown while you can
-- use them, in combat too. Unlike a buff, whether a spell can be used is not hidden in combat on
-- Forever: C_Spell.IsSpellUsable gives plain booleans (EllesmereUI and ForeverAuras rely on it) and
-- SPELL_UPDATE_USABLE fires when the answer changes. So Lua decides here, and can play a sound.
--   Bound.InstallReactiveWatch(ns, { {
--     key = "revenge",            -- settings: <key>React (on), <key>ReactSound (off), <key>ReactArt
--                                 -- (on, with art), <key>ReactPoint (frame position)
--     ranks = { 6572, 6574 },     -- lowest first; the highest known rank is asked; none known: hidden
--     name = "Revenge", icon = "Interface\\Icons\\Ability_Warrior_Revenge", explain = "...",
--     cooldown = 5,               -- optional: its cooldown in seconds, counted from your own cast (being
--                                 -- usable says nothing about a cooldown): see below
--     point = { "CENTER", "UIParent", "CENTER", 0, -170 },
--     art = {                     -- optional: a painted look instead of the game's icon (a switch)
--       size = 64, file = "Interface\\AddOns\\X\\Media\\Revenge",
--       loop = { file = "...", cols = 16, rows = 8, frames = 96, duration = 4 },  -- optional flipbook
--     },
--   }, ... })
-- Shown while usable, and dimmed blue while only the power (rage, energy, mana) is short. While it
-- cools down after your cast it is shown only if it is usable again already (a second block right
-- after Revenge): grey and unlit, with the cooldown sweeping over it, and it lights up (and sounds)
-- when the cooldown is over. Until 96 it stayed hidden for the whole cooldown, so a proc that came
-- during it showed late or not at all. Each watch
-- is a movable frame (<Addon><Key>React, /<slash> unlock). The options get switches on the "Procs"
-- page (ns.ReactiveOptions, called by Options.lua). In combat it also asks ten times a second
-- (since 53): SPELL_UPDATE_USABLE can come late after a block or dodge, and the action bars' own
-- ACTIONBAR_UPDATE_USABLE is listened to as well. A secret answer (never seen, but the client may
-- change) hides the watch rather than guessing.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local SIZE = 44

local function Cap(s) return s:sub(1, 1):upper() .. s:sub(2) end

function lib.InstallReactiveWatch(ns, list)
	local watches = {}
	local M = {}
	ns.modules[#ns.modules + 1] = M
	ns.reactiveWatches = watches

	local function Known(w)
		for i = #w.ranks, 1, -1 do
			local ok, k = pcall(IsPlayerSpell, w.ranks[i])
			if ok and not ns.IsSecret(k) and k then return w.ranks[i] end
		end
	end

	local function Usable(spell)
		if not (C_Spell and C_Spell.IsSpellUsable) then return false, false end
		local ok, usable, noPower = pcall(C_Spell.IsSpellUsable, spell)
		if not ok or ns.IsSecret(usable) or ns.IsSecret(noPower) then return false, false end
		return usable and true or false, noPower and true or false
	end

	local function UseArt(w) return w.art and ns.db[w.key .. "ReactArt"] ~= false end

	local function Layout(w)
		local art = UseArt(w)
		local size = art and (w.art.size or SIZE) or SIZE
		w.frame:SetSize(size, size)
		w.classic:SetShown(not art)
		if w.painted then w.painted:SetShown(art and true or false) end
	end

	local function Tint(w, dim, cooling)
		local r, g, b = 1, 1, 1
		if dim then r, g, b = 0.45, 0.45, 1 elseif cooling then r, g, b = 0.6, 0.6, 0.6 end
		w.icon:SetVertexColor(r, g, b)
		if w.paintTex then w.paintTex:SetVertexColor(r, g, b) end
		w.border:SetShown(not dim and not cooling)
	end

	-- the cooldown over the icon, from our own numbers (the time of the cast and cfg.cooldown): the
	-- game's are secret in combat. Started once per cast, not on every pass.
	local function Sweep(w, cooling)
		local cd = w.sweep
		if not cd then return end
		if not cooling then
			if w.swept then w.swept = nil; cd:Clear() end
			cd:Hide()
			return
		end
		-- the painting is not a square: its still masks the sweep (set again when Painted is switched)
		local mask = UseArt(w) and w.art.file or ""
		if w.sweptMask ~= mask then
			w.sweptMask = mask
			if cd.SetSwipeTexture then pcall(cd.SetSwipeTexture, cd, mask) end
		end
		if w.swept ~= w.coolUntil then
			w.swept = w.coolUntil
			cd:SetCooldown(w.coolUntil - w.cooldown, w.cooldown)
		end
		cd:Show()
	end

	-- the painting: the still while hidden or unlocked; the sheet with its flipbook only while it
	-- plays. A sheet without a running flipbook would show all its frames at once, so if the
	-- flipbook doesn't start, the still stays.
	local function Animate(w, on)
		local tex, loop, still = w.paintTex, w.loop, w.art and w.art.file
		if not tex then return end
		if on and loop then
			if loop:IsPlaying() then return end
			tex:SetTexture(w.art.loop.file); tex:SetTexCoord(0, 1, 0, 1)
			loop:Play()
			if loop:IsPlaying() then return end
		end
		if loop then loop:Stop() end
		if still then
			tex:SetTexture(still); tex:SetTexCoord(0, 1, 0, 1)
		elseif w.art.loop then -- no still: the sheet's first cell
			local l = w.art.loop
			tex:SetTexture(l.file); tex:SetTexCoord(0, 1 / l.cols, 0, 1 / l.rows)
		end
	end

	local function Update(w)
		local f = w.frame
		if not f then return end
		Layout(w)
		w.spell = Known(w)
		if ns.unlocked then -- the preview to place it: the still
			Tint(w, false); Sweep(w, false); Animate(w, false); f:Show()
			return
		end
		local show, dim, cooling = false, false, false
		if ns.db[w.key .. "React"] and w.spell then
			local usable, noPower = Usable(w.spell)
			show = usable or noPower
			dim = noPower and not usable
			-- usable again while it still cools down (a second proc): shown, but not lit yet
			cooling = show and w.coolUntil ~= nil and GetTime() < w.coolUntil
		end
		if show then
			local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(w.spell)
			w.icon:SetTexture((not ns.IsSecret(tex) and tex) or w.icon_ or 134400)
		end
		Tint(w, dim, cooling)
		Sweep(w, cooling)
		-- the sound: once each time it can be pressed (not at login, not while only rage is short or
		-- it still cools down)
		local lit = show and not dim and not cooling
		if lit and not w.lit and w.ready and ns.db[w.key .. "ReactSound"] then
			PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
		end
		w.lit = lit
		w.ready = true
		f:SetShown(show)
		Animate(w, show and not cooling and UseArt(w)) -- the still while it cools down
	end

	-- many events can come in one frame (power ticks while rage moves): one pass on the next frame
	local due = false
	local function Soon()
		if due then return end
		due = true
		C_Timer.After(0, function() due = false; M:Update() end)
	end

	function M:Update() for _, w in ipairs(watches) do Update(w) end end

	local function Build(w)
		local f = CreateFrame("Frame", ns.addonName .. Cap(w.key) .. "React", UIParent)
		f:SetSize(SIZE, SIZE)
		f:SetFrameStrata("LOW")
		w.frame = f
		-- the classic look: the spell's icon with a lit border
		local classic = CreateFrame("Frame", nil, f)
		classic:SetAllPoints(f)
		w.classic = classic
		local icon = classic:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints(classic); icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		icon:SetTexture(w.icon or 134400)
		w.icon, w.icon_ = icon, w.icon
		local border = classic:CreateTexture(nil, "OVERLAY")
		border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		border:SetBlendMode("ADD"); border:SetVertexColor(1, 0.85, 0.3, 1)
		border:SetPoint("CENTER"); border:SetSize(SIZE * 1.8, SIZE * 1.8)
		w.border = border
		-- the painted look
		if w.art then
			local painted = CreateFrame("Frame", nil, f)
			painted:SetAllPoints(f)
			w.painted = painted
			local tex = painted:CreateTexture(nil, "ARTWORK")
			tex:SetAllPoints(painted)
			w.paintTex = tex
			local loop = w.art.loop
			tex:SetTexture(w.art.file or (loop and loop.file))
			if loop then
				local played = pcall(function()
					local ag = tex:CreateAnimationGroup()
					local fb = ag:CreateAnimation("FlipBook")
					fb:SetFlipBookRows(loop.rows); fb:SetFlipBookColumns(loop.cols)
					fb:SetFlipBookFrames(loop.frames); fb:SetDuration(loop.duration or 4)
					ag:SetLooping("REPEAT")
					w.loop = ag
				end)
				if not played then w.loop = nil end -- no flipbook: Animate keeps the still
			end
			if not w.art.file and loop then -- no still: start on the sheet's first cell
				tex:SetTexCoord(0, 1 / loop.cols, 0, 1 / loop.rows)
			end
		end
		if w.cooldown then
			local cd = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
			cd:SetAllPoints(f)
			cd:SetFrameLevel(f:GetFrameLevel() + 5) -- over the icon and the painting
			if cd.SetDrawEdge then cd:SetDrawEdge(false) end
			if cd.SetDrawBling then cd:SetDrawBling(false) end
			cd:Hide()
			w.sweep = cd
		end
		ns.MakeMovable(f, w.key .. "ReactPoint", true)
		ns.ApplyPoint(f, w.key .. "ReactPoint")
		f:Hide()
	end

	function M:Init()
		for _, w in ipairs(watches) do Build(w) end
		local ev = CreateFrame("Frame")
		for _, e in ipairs({ "SPELL_UPDATE_USABLE", "SPELL_UPDATE_COOLDOWN", "PLAYER_TARGET_CHANGED", "SPELLS_CHANGED",
			"PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM", "UNIT_POWER_FREQUENT", "UNIT_HEALTH", "UNIT_SPELLCAST_SUCCEEDED",
			"ACTIONBAR_UPDATE_USABLE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
			pcall(ev.RegisterEvent, ev, e)
		end
		ev:SetScript("OnEvent", function(_, e, unit, _, spellID)
			if e == "UNIT_POWER_FREQUENT" and unit ~= "player" then return end
			if e == "UNIT_HEALTH" and unit ~= "target" then return end
			if e == "UNIT_SPELLCAST_SUCCEEDED" then
				if unit ~= "player" or ns.IsSecret(spellID) then return end
				-- our own cast: its cooldown runs from now; asked again when it is over
				for _, w in ipairs(watches) do
					if w.cooldown then
						for _, id in ipairs(w.ranks) do
							if id == spellID then
								w.coolUntil = GetTime() + w.cooldown
								C_Timer.After(w.cooldown + 0.05, Soon)
							end
						end
					end
				end
			end
			Soon()
		end)
		-- in combat: ask again every 0.1 s, so a proc shows at once even if its event is late
		local tick = 0
		ev:SetScript("OnUpdate", function(_, elapsed)
			tick = tick + elapsed
			if tick < 0.1 then return end
			tick = 0
			if ns.InCombat() then M:Update() end
		end)
		M:Update()
	end

	for _, w in ipairs(list or {}) do
		watches[#watches + 1] = w
		ns.defaults[w.key .. "React"] = true
		ns.defaults[w.key .. "ReactSound"] = false
		ns.defaults[w.key .. "ReactPoint"] = w.point or { "CENTER", "UIParent", "CENTER", 0, -170 }
		if w.art then ns.defaults[w.key .. "ReactArt"] = true end
	end

	-- per watch: its switch with the explanation, then "Painted" and "Sound" side by side; what
	-- those two do is said once, below them all (93: three warrior abilities ran past the page's bottom)
	function ns.ReactiveOptions(p, UI)
		if #watches == 0 then return end
		local half = math.floor(UI.CONTENT_W / 2)
		local art = false
		for _, w in ipairs(watches) do
			p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, w.key .. "React", "Show " .. w.name,
				w.explain or "", function() M:Update() end)) + 2)
			local x = 0
			if w.art then
				art = true
				UI.DBToggle(p, 0, p.y, half, w.key .. "ReactArt", "Painted " .. w.name, nil, function() M:Update() end)
				x = half
			end
			p:Add(select(2, UI.DBToggle(p, x, p.y, UI.CONTENT_W - x, w.key .. "ReactSound", "Sound when " .. w.name .. " is ready")) + 8)
		end
		p:Add(UI.Note(p, p.y, (art and "Painted: art instead of the game's icon. " or "")
			.. "Sound: a warning each time it lights up (not while only the power is short).") + 6)
	end
end
