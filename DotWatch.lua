-- LibBound DotWatch (since 81): your own debuffs on your current hostile target, with the time left
-- drawn by the game. Forever hides the target's auras from addons in instance combat ("Auras cannot be
-- accessed when secret while tainted"), so Lua never reads them: each debuff (or one-at-a-time group)
-- gets a native AuraContainer slot on unit "target", filter "HARMFUL|PLAYER" (fallback "HARMFUL"), and
-- the game hands us its aura button; our StatusBar, icon and seconds are made inside it (the client
-- binds only what the button owns) and bound with SetDurationBar/SetDurationText: the game drains the
-- bar, writes the seconds and shows it all with the debuff (since 84). Lua must never compare, test or do arithmetic on a hidden value here.
--   Bound.InstallDotWatch(ns, {
--     { key = "corruption",        -- settings dot_<key> (on unless default = false)
--       name = "Corruption", icon = 136118, -- icon optional: else the spell's, once the spellbook finds it (82)
--       ids = { 172, 6222, ... },  -- every rank's spell ID (the aura's ID); known ranks are also found
--                                  -- by name in the spellbook
--       duration = 18,             -- seconds, or { [id] = seconds } per rank (the pulse)
--       color = { 0.6, 0.3, 0.9 }, -- optional: the bar's colour (85); else the class colour
--       castIDs = { ... },         -- optional: casts that put it on (default: ids)
--       talent = 18265,            -- optional: shown only when this spell is known (IsPlayerSpell),
--                                  -- or (93) when the entry's name is found in the spellbook
--       default = false,           -- optional: its switch starts off
--       group = "curse", groupName = "Curses", -- optional: one at a time; entries sharing a group share
--                                  -- one slot (settings dot_<group>), named by the last one you cast
--     }, ... }, { default = false }) -- opts.default = false: the whole feature starts off (Lightbound)
-- Settings: dots (on), dotPulse (3 s, 0 = off), dotPoint,
-- dotOthers + dotOthersPoint (a frame with every mob you DoT, 92; your target in it, framed, 93),
-- dotMinimizable (93, off: a right-click on either
-- frame does nothing; on: it minimizes into the dock). An entry found by name in the spellbook is
-- known (93); a debuff you don't know has no slot and no switch on the options page. One look:
-- a bar per debuff (the timelines of 86-91 went in 93; a saved dotLook is ignored).
-- One movable frame <Addon>Dots, shown in combat with a hostile living target (a hidden answer counts
-- as yes), and while frames are unlocked. In combat it shows and hides by alpha: the game's
-- containers inside it may hold hidden values. A debuff you haven't put on shows as a dim slot.
-- Built out of combat only (a /reload in combat waits). No AuraContainer: ns.dotWatchNative == false.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end

local ICON, ROW_H, BAR_W, GAP = 18, 18, 150, 2
local BAR_TEX = "Interface\\Buttons\\WHITE8x8" -- flat (85): the stock bar texture looked dated
local TIME_W = 30 -- bars: room at the right end for the seconds; the name stops before it (85)

local function Safe(fn, ...)
	local ok, v = pcall(fn, ...)
	if not ok then return nil, true end
	return v, false
end

-- the seconds as a bare number ("12", "2m" from 90 s), formatted by the game: the default
-- "12 Seconds" ran into the name (85). Fallback: one-letter units ("12s"); nil: the game's own.
local function TimeFormatter()
	local SU = C_StringUtil
	if not SU then return nil end
	local R = Enum and Enum.NumericRuleFormatRounding
	if SU.CreateNumericRuleFormatter and R then
		local ok, f = pcall(SU.CreateNumericRuleFormatter)
		if ok and f and pcall(f.SetBreakpoints, f, {
			{ threshold = 0, format = "%d", step = 1, rounding = R.Up },
			{ threshold = 90, format = "%dm", step = 60, rounding = R.Up, components = { { div = 60 } } },
		}) then return f end
	end
	if SU.CreateSecondsFormatter then
		local ok, f = pcall(SU.CreateSecondsFormatter)
		if not ok or not f then return nil end
		local A, WS = Enum and Enum.SecondsFormatterAbbreviation, Enum and Enum.SecondsFormatterIntervalWhitespace
		if A and f.SetDefaultAbbreviation then pcall(f.SetDefaultAbbreviation, f, A.OneLetter) end
		if f.SetDesiredUnitCount then pcall(f.SetDesiredUnitCount, f, 1) end
		if WS and f.SetStripIntervalWhitespace then pcall(f.SetStripIntervalWhitespace, f, WS.Strip) end
		return f
	end
end

-- a bar colour that reads under white text: a priest's class colour is white (85)
local function BarColour(cc)
	if not cc or (cc.r > 0.85 and cc.g > 0.85 and cc.b > 0.85) then return 0.55, 0.35, 0.85 end
	return cc.r, cc.g, cc.b
end

function lib.InstallDotWatch(ns, list, opts)
	opts = opts or {}
	local M = {}
	ns.modules[#ns.modules + 1] = M
	local slots, byKey = {}, {}
	for _, e in ipairs(list or {}) do
		local k = e.group or e.key
		local slot = byKey[k]
		if not slot then
			slot = { key = k, name = e.name, icon = e.icon, label = e.groupName or e.name, duration = e.duration,
				members = {}, idSet = {}, default = e.default, colour = e.color }
			byKey[k] = slot
			slots[#slots + 1] = slot
		end
		slot.members[#slot.members + 1] = e
		for _, id in ipairs(e.ids or {}) do slot.idSet[id] = e end
	end
	-- casts that put a debuff on: spell ID -> { slot, entry }
	local castMap = {}
	for _, slot in ipairs(slots) do
		for _, e in ipairs(slot.members) do
			for _, id in ipairs(e.castIDs or e.ids or {}) do castMap[id] = castMap[id] or { slot = slot, entry = e } end
		end
	end
	local W = { slots = slots, entries = list }
	ns.dotWatch = W
	local O = { mobs = {}, order = {}, blocks = {}, log = {} } -- your other mobs (92): filled further down
	W.others = O

	ns.defaults.dots = opts.default ~= false
	ns.defaults.dotPulse = 3
	ns.defaults.dotPoint = { "CENTER", "UIParent", "CENTER", 0, -180 }
	ns.defaults.dotOthers = opts.default ~= false
	ns.defaults.dotOthersPoint = { "CENTER", "UIParent", "CENTER", 240, -180 }
	ns.defaults.dotMinimizable = false -- 93: a right-click on them minimizes only when this is on
	for _, slot in ipairs(slots) do ns.defaults["dot_" .. slot.key] = slot.default ~= false end

	local frame
	-- both frames ask this before a right-click minimizes them (Card.lua, 93)
	local function CanMinimize() return ns.db ~= nil and ns.db.dotMinimizable == true end

	local function KnownMember(slot, e)
		-- found by name in your spellbook (93): known, whatever IsPlayerSpell says of Classic IDs
		if e.inBook then return true end
		if e.talent then
			local k = Safe(IsPlayerSpell, e.talent)
			if not (ns.IsSecret(k) or k) then return false end
		end
		for id, owner in pairs(slot.idSet) do
			if owner == e then
				local k = Safe(IsPlayerSpell, id)
				if ns.IsSecret(k) or k then return true end
			end
		end
		-- the aura's ID may not be a spell you learn: the cast's is
		for _, id in ipairs(e.castIDs or {}) do
			local k = Safe(IsPlayerSpell, id)
			if ns.IsSecret(k) or k then return true end
		end
		return false
	end

	-- seconds the shown member lasts: per rank, the highest known rank's value
	local function Duration(e)
		-- what the game said the debuff lasts, when it could be read (Forever's differ from Classic's) (87)
		local learned = ns.db and ns.db.dotDur and ns.db.dotDur[e.name]
		if type(learned) == "number" and learned > 0 then return learned end
		local d = e.duration
		if type(d) ~= "table" then return d or 30 end
		local best, bestID
		for id, sec in pairs(d) do
			local k = Safe(IsPlayerSpell, id)
			if (ns.IsSecret(k) or k) and (not bestID or id > bestID) then best, bestID = sec, id end
		end
		if best then return best end
		for _, sec in pairs(d) do best = math.max(best or 0, sec) end
		return best or 30
	end

	-- known: some member is; the slot shows the member you cast last, else the first one you know
	local function Known(slot)
		local first
		for _, e in ipairs(slot.members) do
			e.known = KnownMember(slot, e)
			if e.known and not first then first = e end
		end
		local cur = (slot.cast and slot.cast.known) and slot.cast or first or slot.members[1]
		slot.cur = cur
		slot.name, slot.icon, slot.duration = cur.name, cur.icon, Duration(cur)
		if slot.text then slot.text:SetText(slot.name) end
		if slot.iconTex then slot.iconTex:SetTexture(slot.icon or 134400) end
		-- inside the game's button: a refusal waits for the next look
		if slot.mover and not slot.iconBound then pcall(slot.mover.SetTexture, slot.mover, slot.icon or 134400) end -- else the game sets it
		return first ~= nil
	end


	-- the slots shown: switched on and known (known is worked out out of combat)
	function ns.DotSlots()
		local out = {}
		for _, slot in ipairs(slots) do
			if ns.db and ns.db["dot_" .. slot.key] ~= false and slot.known ~= false then out[#out + 1] = slot end
		end
		return out
	end

	local function HostileTarget()
		local exists = Safe(UnitExists, "target")
		if not ns.IsSecret(exists) and not exists then return false end
		local attack = Safe(UnitCanAttack, "player", "target")
		if not ns.IsSecret(attack) and not attack then return false end
		local dead = Safe(UnitIsDead, "target")
		if not ns.IsSecret(dead) and dead then return false end
		return true
	end

	local SetUp, PlaceBar, CastOnTarget, RetryOff

	-- the game shows or hides the aura's button, and with it our bar, icon and seconds: they live
	-- inside it (the client drives only what the button owns, and in combat it refuses every call
	-- from us into that subtree, since 84). Lua only notes it, for the pulse.
	function SetUp(slot, up)
		slot.up = up
	end

	-- the button over the row's icon, the bar along the row. Out of combat only (a refusal is caught
	-- by the caller). The clip spans icon and bar: the icon (a texture of the bar) sits on the button
	function PlaceBar(slot)
		local sb, ab, clip = slot.bar, slot.button, slot.clip
		if not sb then return end
		local tex = sb:GetStatusBarTexture()
		ab:ClearAllPoints(); clip:ClearAllPoints(); sb:ClearAllPoints()
		slot.timeText:ClearAllPoints()
		slot.flash:ClearAllPoints()
		ab:SetAllPoints(slot.iconTex)
		clip:SetPoint("LEFT", ab, "LEFT"); clip:SetSize(ICON + GAP + BAR_W, ICON)
		sb:SetOrientation("HORIZONTAL")
		sb:SetPoint("LEFT", clip, "LEFT", ICON + GAP, 0); sb:SetSize(BAR_W, ICON)
		if tex then tex:SetVertexColor(slot.r or 0.6, slot.g or 0.45, slot.b or 0.9, 0.9) end
		slot.mover:ClearAllPoints(); slot.mover:SetAllPoints(ab); slot.mover:Show()
		slot.timeText:SetPoint("RIGHT", clip, "RIGHT", -4, 0)
		slot.flash:SetAllPoints(slot.row)
	end

	-- the game hands over the aura button (now or when the debuff first comes). Everything it shows
	-- for us is made here, inside it: the client binds only what the button owns ("must be the owner
	-- or a direct or indirect descendant of owner", seen in game with 83), and in combat refuses our
	-- calls into it, so nothing is touched there again until the fight ends (since 84)
	local function Init(slot, ab)
		ab:ClearAllPoints()
		if ab.SetMouseClickEnabled then ab:SetMouseClickEnabled(false) end
		if ab.SetMouseMotionEnabled then ab:SetMouseMotionEnabled(false) end
		ab:SetFrameLevel(slot.row:GetFrameLevel() + 2)
		-- the game's buttons take no script hooks: a frame of our own inside says when it shows.
		-- Made first: if the game refuses a child frame, nothing of ours is left behind (since 83)
		local watch = CreateFrame("Frame", nil, ab)
		watch:SetSize(1, 1); watch:SetPoint("CENTER")
		watch:SetScript("OnShow", function() SetUp(slot, true) end)
		watch:SetScript("OnHide", function() SetUp(slot, false) end)
		-- the button's own icon goes: the game writes the debuff's icon into ours (SetIcon), which a
		-- group needs, as Lua can't change it in combat
		local icon = ab.GetIcon and ab:GetIcon()
		if icon then icon:Hide() end
		local clip = CreateFrame("Frame", nil, ab)
		clip:SetClipsChildren(true)
		local sb = CreateFrame("StatusBar", nil, clip)
		sb:SetStatusBarTexture(BAR_TEX)
		local mover = sb:CreateTexture(nil, "OVERLAY")
		mover:SetSize(ICON, ICON); mover:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		mover:SetTexture(slot.icon or 134400)
		-- a thin dark edge round the icon (87), made here like everything the button shows
		local edge = sb:CreateTexture(nil, "ARTWORK")
		edge:SetColorTexture(0, 0, 0, 0.9)
		edge:SetPoint("TOPLEFT", mover, "TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", mover, "BOTTOMRIGHT", 1, -1)
		local okI, errI = false, nil
		if ab.SetIcon then okI, errI = pcall(ab.SetIcon, ab, mover) end
		if not okI and errI then slot.iconErr = tostring(errI) end
		ab:SetDurationBar(sb, { direction = Enum.StatusBarTimerDirection.RemainingTime })
		-- the seconds, written by the game; a refused binding leaves the bar without a number
		local textHost = CreateFrame("Frame", nil, clip)
		textHost:SetAllPoints(clip); textHost:SetFrameLevel(sb:GetFrameLevel() + 3)
		local fs = textHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
		local opts = { textFormatter = TimeFormatter() }
		local okT, errT = pcall(ab.SetDurationText, ab, fs, opts)
		if not okT and opts.textFormatter then okT, errT = pcall(ab.SetDurationText, ab, fs, {}) end
		if not okT then fs:Hide(); slot.timeErr = tostring(errT) end
		slot.timeText, slot.timeBound = fs, okT and true or false
		slot.bar, slot.button, slot.mover, slot.watch = sb, ab, mover, watch
		slot.clip, slot.iconBound = clip, okI and true or false
		slot.bound = true
		PlaceBar(slot)
		local vis = Safe(ab.IsVisible, ab)
		SetUp(slot, not ns.IsSecret(vis) and vis and true or false)
	end

	local function Container(slot)
		local c = CreateFrame("AuraContainer", nil, slot.row, "CustomAuraContainerTemplate")
		c:SetAllPoints(slot.row)
		c:EnableMouse(false)
		local map = {}
		for id in pairs(slot.idSet) do map[id] = true end
		local function Add(filter)
			return pcall(c.AddAuraSlot, c, "LB_DOT_" .. slot.key, filter, {
				sortMethod = 0, sortDirection = 0,
				candidateFilters = { includeSpellIDs = map },
				-- run through securecall, which swallows errors: keep them for /<slash> dots
				initializeFrame = function(ab)
					local ok, err = pcall(Init, slot, ab)
					if not ok then slot.initErr = tostring(err) end
				end,
			})
		end
		local ok, err = Add("HARMFUL|PLAYER")
		if ok then
			slot.filter = "HARMFUL|PLAYER"
		else
			slot.filterErr = tostring(err)
			ok, err = Add("HARMFUL")
			if not ok then error(err) end
			slot.filter = "HARMFUL"
		end
		c:SetUnit("target")
		-- never SetShown on it: refused once the game's buttons hold secrets (ProcWatch.lua)
		pcall(c.SetEnabled, c, true)
		slot.container = c
	end

	local function Row(slot)
		local row = CreateFrame("Frame", nil, frame)
		row:SetSize(ICON + GAP + BAR_W, ROW_H)
		slot.row = row
		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(row); bg:SetColorTexture(0, 0, 0, 0.6)
		slot.bg = bg
		local icon = row:CreateTexture(nil, "ARTWORK")
		icon:SetSize(ICON, ICON); icon:SetPoint("LEFT")
		icon:SetTexture(slot.icon or 134400); icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		icon:SetDesaturated(true); icon:SetAlpha(0.45)
		slot.iconTex = icon
		local area = CreateFrame("Frame", nil, row)
		area:SetPoint("TOPLEFT", icon, "TOPRIGHT", GAP, 0); area:SetPoint("BOTTOMRIGHT")
		slot.barArea = area
		local sample = area:CreateTexture(nil, "ARTWORK")
		sample:SetAllPoints(area); sample:SetTexture(BAR_TEX)
		sample:SetVertexColor(slot.r or 0.6, slot.g or 0.45, slot.b or 0.9, 0.6)
		sample:Hide()
		slot.sample = sample
		-- the name over the bar the game drains
		local over = CreateFrame("Frame", nil, row)
		over:SetAllPoints(area); over:SetFrameLevel(row:GetFrameLevel() + 10)
		local text = over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		text:SetPoint("LEFT", 4, 0); text:SetPoint("RIGHT", -TIME_W, 0)
		text:SetJustifyH("LEFT"); text:SetWordWrap(false); text:SetText(slot.name)
		slot.text, slot.over = text, over
		-- the pulse near the end: a flash over the row
		local flash = CreateFrame("Frame", nil, frame)
		flash:SetFrameLevel(row:GetFrameLevel() + 12)
		local ft = flash:CreateTexture(nil, "OVERLAY")
		ft:SetAllPoints(flash); ft:SetColorTexture(1, 0.3, 0.2, 0.35)
		local ag = flash:CreateAnimationGroup()
		ag:SetLooping("BOUNCE")
		local fade = ag:CreateAnimation("Alpha")
		fade:SetFromAlpha(1); fade:SetToAlpha(0.15); fade:SetDuration(0.4)
		flash:SetAllPoints(row)
		flash:Hide()
		slot.flash, slot.pulse = flash, ag
	end

	local function Build()
		if W.built or InCombatLockdown() then return end
		W.built = true
		-- the template lives in a load-on-demand Blizzard addon (as in ProcWatch.lua)
		if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
			pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
		end
		local _, class = UnitClass("player")
		local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		frame = CreateFrame("Frame", ns.addonName .. "Dots", UIParent)
		frame:SetSize(ICON + GAP + BAR_W, ROW_H)
		frame:SetFrameStrata("LOW")
		frame:SetAlpha(0)
		W.frame = frame
		local native = true
		for _, slot in ipairs(slots) do
			local c = slot.colour
			if c then slot.r, slot.g, slot.b = c[1], c[2], c[3] else slot.r, slot.g, slot.b = BarColour(cc) end
			Row(slot)
			-- seconds per rank resolved before the game may hand over a button (PlaceBar needs them)
			slot.known = Known(slot)
			local ok, err = pcall(Container, slot)
			if not ok then native = false; slot.nativeErr = tostring(err) end
		end
		W.native = native
		ns.dotWatchNative = native
		frame.canMinimize = CanMinimize
		ns.MakeMovable(frame, "dotPoint")
		frame.fadeOnly = true -- holds the game's containers: minimizing fades it in combat, never Hide (Card.lua)
		ns.ApplyPoint(frame, "dotPoint")
	end

	-- out of combat: a row per debuff shown
	local function Layout()
		local list = ns.DotSlots()
		local shown = {}
		for i, slot in ipairs(list) do shown[slot] = i end
		local y = 0
		for _, slot in ipairs(slots) do
			slot.row:SetShown(shown[slot] and true or false)
			slot.index = shown[slot]
			if shown[slot] then
				slot.row:ClearAllPoints()
				slot.row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
				y = y + ROW_H + GAP
				pcall(PlaceBar, slot)
			end
		end
		frame:SetSize(ICON + GAP + BAR_W, math.max(ROW_H, y - GAP))
	end

	-- shown by alpha; while invisible it lets the mouse through (else a right-click there would
	-- minimize it), while shown it takes the mouse like every box (Card.lua)
	local function SetVisible(show)
		-- minimized into the dock: out of sight (the dock fades it in combat; don't undo that)
		if show and not ns.unlocked and ns.db.minimized and ns.db.minimized.dotPoint then show = false end
		frame:SetAlpha(show and 1 or 0)
		if frame.vis == show then return end
		-- the mouse calls may be blocked in combat if the containers make the frame protected:
		-- no error, try again on the next look (since 83)
		local ok = pcall(function()
			if show then
				lib.CardMouse(ns, frame)
			else
				frame:EnableMouse(false)
				if frame.SetMouseMotionEnabled then frame:SetMouseMotionEnabled(false) end
				if frame.SetMouseClickEnabled then frame:SetMouseClickEnabled(false) end
			end
		end)
		if ok then frame.vis = show end
	end

	local function Update()
		Build()
		if not frame then return end
		local calm = not InCombatLockdown()
		if calm then
			for _, slot in ipairs(slots) do slot.known = Known(slot) end
			Layout()
			frame:Show()
		end
		for _, slot in ipairs(slots) do
			slot.sample:SetShown(ns.unlocked and true or false)
		end
		local show
		if ns.unlocked then show = true
		elseif not ns.db.dots or not W.native then show = false
		else show = ns.InCombat() and HostileTarget() end
		frame.vis = nil -- unlocking changes the mouse rules: apply them again
		SetVisible(show and true or false)
	end
	M.Update = Update
	ns.DotRefresh = Update

	-- the group slot shows the member you cast last
	local function Relabel(slot, e)
		slot.cur, slot.cast = e, e
		slot.name, slot.icon, slot.duration = e.name, e.icon, Duration(e)
		slot.text:SetText(slot.name)
		slot.iconTex:SetTexture(slot.icon or 134400)
		-- inside the game's button: refused in combat; the next layout out of combat catches up
		if slot.mover and not slot.iconBound then pcall(slot.mover.SetTexture, slot.mover, slot.icon or 134400) end -- else the game sets it
		-- in combat the client may refuse changes to a bar it drains: keep going (since 83)
		if slot.bar and slot.index then pcall(PlaceBar, slot) end
	end

	-- Which mob a cast went to, and which is the target (93). A mob is keyed by its GUID when
	-- readable; else by its nameplate: UnitIsUnit(unit, "nameplateN") still answers where Forever
	-- hides the GUID (instances, and maybe open-world combat). A plate token passes to another mob
	-- once its plate goes, so each appearance of a token gets a fresh key; a removed plate unlinks its
	-- key and that mob's bars just run out. A mob keeps every key it was seen under (the GUID read at
	-- the pull, its plate in the fight). With neither, the other-mobs frame can't follow it (before
	-- 93 every such cast was "?" and dropped, silently: the frame never showed); the pulse still
	-- counts from the cast ("target:<n>", a new n per target change). Names may be hidden: they are
	-- only shown, never compared (id.label); id.name is a readable one. Secrecy is checked first.
	local PLATES = {}
	for i = 1, 40 do PLATES[i] = "nameplate" .. i end
	local plateKey, plateSerial = {}, {}
	local targetGen, tIdent, fIdent = 0, nil, nil
	local function Readable(v)
		if ns.IsSecret(v) or v == nil then return nil end
		return v
	end
	local function PlateKey(token)
		local k = plateKey[token]
		if not k then
			plateSerial[token] = (plateSerial[token] or 0) + 1
			k = "plate:" .. token .. ":" .. plateSerial[token]
			plateKey[token] = k
		end
		return k
	end
	local function FindPlate(unit)
		for _, p in ipairs(PLATES) do
			-- a hidden "exists" may still be a plate: UnitIsUnit's readable yes is enough
			local ex = Safe(UnitExists, p)
			if (ns.IsSecret(ex) or ex) and Readable((Safe(UnitIsUnit, unit, p))) then return p end
		end
	end
	-- a unit's keys: { keys, strong (GUID or plate among them), how = "GUID" | "nameplate", name, label }
	local function Ident(unit, isTarget)
		local id = { keys = {} }
		local g = Readable((Safe(UnitGUID, unit)))
		if g then id.keys[#id.keys + 1] = g; id.how = "GUID" end
		local p = FindPlate(unit)
		if p then id.keys[#id.keys + 1] = PlateKey(p); id.how = id.how or "nameplate" end
		id.strong = (g or p) and true or false
		if isTarget then id.keys[#id.keys + 1] = "target:" .. targetGen end -- the pulse; and the same target, re-keyed
		local n = Safe(UnitName, unit)
		if ns.IsSecret(n) then id.label, id.hasLabel = n, true -- shown, never tested
		elseif type(n) == "string" and n ~= "" then id.name, id.label, id.hasLabel = n, n, true end
		return id
	end
	-- the target's and the focus's keys, kept until they, the nameplates or the combat state change
	local function TargetIdent()
		if tIdent then return tIdent end
		local ex = Safe(UnitExists, "target")
		if not ns.IsSecret(ex) and not ex then tIdent = { keys = {}, none = true }
		else tIdent = Ident("target", true) end
		if O.Link then O.Link(tIdent) end -- a mob it already is learns its new keys (a plate that came)
		return tIdent
	end
	local function FocusIdent()
		if fIdent then return fIdent end
		local ex = Safe(UnitExists, "focus")
		if not ns.IsSecret(ex) and not ex then fIdent = { keys = {}, none = true }
		else fIdent = Ident("focus") end
		if O.Link then O.Link(fIdent) end -- as the target: a mob it already is learns its new keys
		return fIdent
	end
	local function TargetChanged() targetGen = targetGen + 1; tIdent = nil end
	local function SharesKey(a, b)
		for _, k in ipairs(a.keys) do
			for _, k2 in ipairs(b.keys) do if k == k2 then return true end end
		end
		return false
	end
	-- why casts were kept or dropped, for /<slash> dots (93)
	local function Note(text)
		local log = O.log
		log[#log + 1] = { at = GetTime(), text = text }
		if #log > 8 then table.remove(log, 1) end
	end
	ns.DotNote = Note
	-- where a cast was sent (UNIT_SPELLCAST_SENT names it): the target then, or another mob by name
	-- (mouseover, focus). Kept per cast GUID until it lands.
	local sent = {}
	-- the game hid where it went: most likely the target, so the pulse counts it there; but with a
	-- mouseover or focus that is another mob, it may have gone to that one: the mobs frame leaves it out
	local function Unresolved()
		local tid = TargetIdent()
		if tid.none then return tid end
		for _, u in ipairs({ "mouseover", "focus" }) do
			local ex = Safe(UnitExists, u)
			if not ns.IsSecret(ex) and ex then
				local same = Safe(UnitIsUnit, u, "target")
				if ns.IsSecret(same) or not same then
					local id = {}
					for k, v in pairs(tid) do id[k] = v end
					id.unsure = "the game hides where it went, and the " .. u .. " is another mob"
					return id
				end
			end
		end
		return tid
	end
	local function SentIdent(name)
		if ns.IsSecret(name) or name == nil or name == "" then return Unresolved() end
		-- the mob it went to: the mouseover or focus of that name, unless it is the target. Same
		-- name as the target but another mob: can't be told which got it, so no timer.
		local cur = Safe(UnitName, "target")
		local curKnown = not ns.IsSecret(cur)
		local targetMatch = not curKnown or cur == name
		for _, u in ipairs({ "mouseover", "focus" }) do
			local n = Safe(UnitName, u)
			if not ns.IsSecret(n) and n == name then
				local same = Safe(UnitIsUnit, u, "target")
				if ns.IsSecret(same) then return nil, "can't tell the " .. u .. " from the target" end
				if not same then
					if targetMatch then return nil, "the " .. u .. " has the target's name" end
					local id = Ident(u)
					id.name, id.label, id.hasLabel = name, name, true
					if not id.strong then id.keys[#id.keys + 1] = "name:" .. name end -- the pulse, once it is the target
					return id
				end
			end
		end
		if targetMatch then
			local tid = TargetIdent()
			if tid.name or tid.none then return tid end -- (label may be hidden: never tested)
			return { keys = tid.keys, strong = tid.strong, how = tid.how, name = name, label = name, hasLabel = true }
		end
		-- a mob by name that isn't the target, mouseover or focus (a /cast macro): the pulse only
		return { keys = { "name:" .. name }, strong = false, name = name, label = name, hasLabel = true }
	end
	function ns.DotSent(castGUID, name)
		if ns.IsSecret(castGUID) or castGUID == nil then return end
		local id, why = SentIdent(name)
		sent[castGUID] = id or { drop = why }
	end
	local hinted -- the nameplate hint, once a session
	function ns.DotCast(id, castGUID)
		local cast
		if not ns.IsSecret(castGUID) and castGUID ~= nil then
			cast = sent[castGUID]
			sent[castGUID] = nil
		end
		local hit = castMap[id]
		if not hit then O.lastOther = id return end -- not one of the DoTs: the report names it
		local slot, e = hit.slot, hit.entry
		local now = GetTime()
		slot.castID = id
		-- per target: when, and which member (a group's members last differently long)
		slot.casts = slot.casts or {}
		local tid = TargetIdent()
		-- no record of where it was sent (a hidden cast GUID): as a hidden destination
		cast = cast or Unresolved()
		if cast.drop then Note(e.name .. ": dropped, " .. cast.drop) return end
		if cast.none then Note(e.name .. ": dropped, no target") return end
		local onTarget = cast == tid or SharesKey(cast, tid)
		-- still the target, which the game now names better (its plate came while the spell flew)
		if onTarget and not cast.strong and tid.strong then
			local nowId = { keys = tid.keys, strong = true, how = tid.how, name = tid.name or cast.name, unsure = cast.unsure }
			if tid.hasLabel then nowId.label, nowId.hasLabel = tid.label, true
			elseif cast.hasLabel then nowId.label, nowId.hasLabel = cast.label, true end
			cast = nowId
		elseif onTarget and cast ~= tid then
			-- the same mob seen two ways (its GUID when sent, its plate now): keep both keys, so the
			-- record is found again by either
			local keys, seen = {}, {}
			for _, list in ipairs({ cast.keys, tid.keys }) do
				for _, k in ipairs(list) do if not seen[k] then seen[k] = true; keys[#keys + 1] = k end end
			end
			local both = { keys = keys, strong = cast.strong or tid.strong, how = cast.how or tid.how, name = cast.name or tid.name, unsure = cast.unsure }
			if cast.hasLabel then both.label, both.hasLabel = cast.label, true
			elseif tid.hasLabel then both.label, both.hasLabel = tid.label, true end
			cast = both
		end
		local rec = { at = now, entry = e }
		for _, k in ipairs(cast.keys) do slot.casts[k] = rec end
		if cast.unsure then
			Note(("%s: not in the mobs frame, %s"):format(e.name, cast.unsure))
		elseif cast.strong then
			if O.Cast then O.Cast(cast, slot, e, now) end
			Note(("%s on %s: kept, known by %s%s"):format(e.name, cast.name or "?", cast.how or "?",
				onTarget and ", your target" or ""))
		else
			Note(("%s on %s: not in the mobs frame, the game hides which mob it is (no GUID, no nameplate)")
				:format(e.name, cast.name or "?"))
			if not hinted and ns.db.dotOthers then
				hinted = true
				ns.Print("the game hides which mob is which here: turn on enemy nameplates (V) to see your DoTs on every mob.")
			end
		end
		-- only a cast on the current target changes what its slot shows (others wait for Retarget)
		if onTarget and slot.cast ~= e then Relabel(slot, e) end
	end

	-- your last cast of this slot on the current target (by any of its keys, or by name when it was
	-- sent at a mouseover or focus before that mob became the target)
	function CastOnTarget(slot)
		local tid = TargetIdent()
		if tid.none then return nil end
		-- the newest of what matches by key (the mob's record, a cast under one of the target's keys)
		local best
		local function Take(r) if r and (not best or r.at > best.at) then best = r end end
		local mob = O.Find and O.Find(tid)
		if mob then Take(mob.dots[slot.key]) end
		if slot.casts then
			for _, k in ipairs(tid.keys) do Take(slot.casts[k]) end
			-- by name only when nothing names it better: another mob may share the name
			if not best and tid.name then Take(slot.casts["name:" .. tid.name]) end
		end
		return best
	end

	local function Pulse(slot, now)
		local want = false
		local p = ns.db.dotPulse or 0
		local rec = CastOnTarget(slot)
		if slot.up and p > 0 and rec then
			local left = Duration(rec.entry) - (now - rec.at)
			want = left <= p and left > -1
		end
		if want and not slot.pulse:IsPlaying() then
			slot.flash:Show(); slot.pulse:Play()
		elseif not want and slot.pulse:IsPlaying() then
			slot.pulse:Stop(); slot.flash:Hide()
		end
	end

	-- every rank you know, found by name in the spellbook (the aura's ID is the cast's): added to the
	-- slot and to the game's filter, out of combat
	local function ScanBook()
		local SB = C_SpellBook
		if not (SB and SB.GetNumSpellBookSkillLines) then return end
		if InCombatLockdown() then W.scanLater = true return end -- run when the fight ends
		W.scanLater = nil
		local byName = {}
		for _, slot in ipairs(slots) do
			for _, e in ipairs(slot.members) do byName[e.name] = { slot = slot, entry = e } end
		end
		local n = Safe(SB.GetNumSpellBookSkillLines)
		if type(n) ~= "number" then return end
		for _, slot in ipairs(slots) do
			for _, e in ipairs(slot.members) do e.inBook = nil end -- a talent unlearned: gone again
		end
		local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
		for line = 1, math.min(n, 20) do
			local info = Safe(SB.GetSpellBookSkillLineInfo, line)
			local count = type(info) == "table" and ns.Clean(info.numSpellBookItems)
			if type(count) == "number" then
				local off = ns.Clean(info.itemIndexOffset) or 0
				for i = off + 1, off + math.min(count, 200) do
					local it = Safe(SB.GetSpellBookItemInfo, i, bank)
					local id = type(it) == "table" and ns.Clean(it.spellID)
					local name = SB.GetSpellBookItemName and ns.Clean((Safe(SB.GetSpellBookItemName, i, bank)))
					if not name and type(id) == "number" and C_Spell and C_Spell.GetSpellName then
						name = ns.Clean((Safe(C_Spell.GetSpellName, id)))
					end
					local hit = name and byName[name]
					-- a spell you will learn later (FutureSpell) is listed too: not known yet
					local kind = type(it) == "table" and ns.Clean(it.itemType)
					local future = kind ~= nil and Enum and Enum.SpellBookItemType and kind == Enum.SpellBookItemType.FutureSpell
					if hit and not future then hit.entry.inBook = true end
					-- a spell with no icon in the list (Forever's own): the spell's (since 82)
					if type(id) == "number" and hit and not hit.entry.icon and C_Spell and C_Spell.GetSpellTexture then
						local tex = ns.Clean((Safe(C_Spell.GetSpellTexture, id)))
						if tex then hit.entry.icon = tex end
					end
					if type(id) == "number" and hit and not hit.slot.idSet[id] then
						hit.slot.idSet[id] = hit.entry
						castMap[id] = castMap[id] or hit
						hit.slot.newIDs = true
					end
				end
			end
		end
		for _, slot in ipairs(slots) do
			if slot.newIDs and slot.container then
				local map = {}
				for id in pairs(slot.idSet) do map[id] = true end
				pcall(slot.container.SetAuraSlotCandidateFilters, slot.container, "LB_DOT_" .. slot.key, { includeSpellIDs = map })
			end
			slot.newIDs = nil
		end
	end

	-- a new target: the containers follow it (disabled while the unit changes)
	-- one container onto the target; the client may refuse a call: the slot is marked off and tried
	-- again on the next look (since 83)
	local function Point(slot)
		local c = slot.container
		pcall(c.SetEnabled, c, false)
		local okU, errU = pcall(c.SetUnit, c, "target")
		local okE, errE = pcall(c.SetEnabled, c, true)
		slot.off = not (okU and okE) or nil
		if slot.off then slot.retargetErr = tostring(okU and errE or errU) end
	end
	function RetryOff()
		for _, slot in ipairs(slots) do
			if slot.off and slot.container then Point(slot) end
		end
	end
	local function Retarget()
		for _, slot in ipairs(slots) do
			local c = slot.container
			if c then Point(slot) end
			-- a group shows what you cast on this mob (its duration too), if you cast one here
			local rec = CastOnTarget(slot)
			if rec and rec.entry ~= slot.cur and slot.text then Relabel(slot, rec.entry) end
		end
	end

	-- /<slash> dots: what each slot set up, for a bug report
	function ns.DotReport()
		if not W.built then ns.Print("DoT timers: not built yet (they wait for the end of the fight).") return end
		ns.Print(("DoT timers: native %s, on %s"):format(tostring(W.native), tostring(ns.db.dots)))
		for _, slot in ipairs(slots) do
			local n = 0
			for _ in pairs(slot.idSet) do n = n + 1 end
			ns.Print(("%s: native %s, filter %s, up %s, known %s, ids %d, button %s, last cast %s"):format(slot.key,
				tostring(slot.container ~= nil), tostring(slot.filter), tostring(slot.up), tostring(slot.known), n,
				tostring(slot.button ~= nil), slot.castID and (tostring(slot.castID) .. " (" .. slot.name .. ")") or "none"))
			if slot.off then ns.Print("  off: the client refused pointing it at the target (tried again)") end
			ns.Print(("  seconds %s"):format(tostring(slot.timeBound)))
			for _, k in ipairs({ "nativeErr", "filterErr", "initErr", "timeErr", "iconErr", "retargetErr" }) do
				if slot[k] then ns.Print("  " .. k .. ": " .. slot[k]) end
			end
		end
		-- the mobs frame (93): what the game lets us see of the target now, and the last casts
		local g = Safe(UnitGUID, "target")
		local nm = Safe(UnitName, "target")
		local plate = FindPlate("target")
		local function State(v) if ns.IsSecret(v) then return "hidden" elseif v == nil then return "none" end return "readable" end
		local mobs = 0
		for _, mob in ipairs(O.order) do if not mob.gone then mobs = mobs + 1 end end
		ns.Print(("Mobs frame: on %s, %d mobs, can be minimized %s. Target: GUID %s, name %s, nameplate %s"):format(
			tostring(ns.db.dotOthers), mobs, tostring(ns.db.dotMinimizable), State(g), State(nm), plate or "none"))
		local now = GetTime()
		if #O.log == 0 then ns.Print("  no DoT cast yet") end
		if O.lastOther then ns.Print(("  your last other spell: %s (not one of the DoTs here)"):format(tostring(O.lastOther))) end
		for _, l in ipairs(O.log) do ns.Print(("  %ds ago: %s"):format(math.floor(now - l.at + 0.5), l.text)) end
	end

	local ROW = 30 -- a row of two debuff switches (93)
	function ns.DotWatchOptions(p, UI)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dots", "Show DoT timers",
			"Your debuffs on your target with the time left, in combat. The game draws the timers, also in dungeons.",
			function() Update() end)) + 6)
		p:Add(select(2, UI.Slider(p, p.y, "Pulse in the last", "dotPulse", 0, 10, 1, " s")) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dotOthers", "Show every mob you DoT",
			"A frame of its own: each mob with your DoTs, your target framed, a timer per DoT counted from your cast. In dungeons the game hides which mob is which: turn on enemy nameplates.",
			function() O.Draw(GetTime()) end)) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dotMinimizable", "Can be minimized",
			"A right-click on the DoT frame or the mobs frame puts it in the dock. Off: a right-click does nothing.",
			function() if O.ApplyMinimizable then O.ApplyMinimizable() end end)) + 6)
		-- a switch per debuff, two to a row (93); one whose spell you don't know (a talent, a racial,
		-- not learned yet) has none. Placed again whenever the page shows: what you know changes
		local half = math.floor(UI.CONTENT_W / 2)
		local top, rows = p.y, {}
		for _, slot in ipairs(slots) do
			local row = UI.DBToggle(p, 0, top, half, "dot_" .. slot.key, slot.label, nil, function() Update() end)
			rows[#rows + 1] = { slot = slot, row = row }
		end
		local function Place()
			local i = 0
			for _, r in ipairs(rows) do
				local show = r.slot.known ~= false
				r.row:SetShown(show)
				if show then
					r.row:ClearAllPoints()
					r.row:SetPoint("TOPLEFT", (i % 2) * half, top - math.floor(i / 2) * ROW)
					i = i + 1
				end
			end
		end
		Place()
		p:HookScript("OnShow", Place)
		W.optionRows = rows -- for the tests
		p:Add(math.ceil(#rows / 2) * ROW)
	end

	-- Your mobs (92; 93: every mob, the target marked) --------------------------------------
	-- A frame of its own (<Addon>DotOthers, settings dotOthers, dotOthersPoint): a block per mob you
	-- put a DoT on, your current target's framed and its name lit, a bar per DoT counting down from
	-- your cast (your own casts are never hidden; the duration is the learned one). Next to a name:
	-- its raid mark and "focus", when the game says. A mob is keyed as Ident says. Plain frames of
	-- ours, so they update freely in combat. A mob goes when it is seen dead (target, mouseover,
	-- focus or a nameplate), when its last timer runs out, and when the fight ends.
	-- O.mobs: key -> mob; O.order: the mobs, oldest first. mob.label may be hidden: only shown.
	local OB_W, OB_ICON, OB_ROW, OB_HEAD, OB_MAX = 180, 14, 15, 15, 6
	local MARK = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:12:12|t"
	local LIT = { 1, 0.82, 0.2 } -- the target's frame and name
	local oframe
	local function OFrame()
		if oframe then return oframe end
		oframe = CreateFrame("Frame", ns.addonName .. "DotOthers", UIParent)
		oframe:SetSize(OB_W, 40); oframe:SetFrameStrata("LOW")
		oframe.canMinimize = CanMinimize
		ns.MakeMovable(oframe, "dotOthersPoint")
		ns.ApplyPoint(oframe, "dotOthersPoint")
		oframe:Hide()
		-- while shown: the bars count down, dead mobs go (made on first use: the settings exist by then)
		local otick = 0
		oframe:SetScript("OnUpdate", function(_, dt)
			otick = otick + dt
			if otick < 0.1 then return end
			otick = 0
			O.Draw(GetTime())
		end)
		return oframe
	end
	local function OBlock(i)
		local b = O.blocks[i]
		if b then return b end
		b = CreateFrame("Frame", nil, OFrame())
		b:SetWidth(OB_W)
		b.bg = b:CreateTexture(nil, "BACKGROUND"); b.bg:SetAllPoints(b)
		-- the target's frame: four thin edges
		b.edges = {}
		for k, pts in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
			local t = b:CreateTexture(nil, "BORDER")
			t:SetPoint(pts[1]); t:SetPoint(pts[2])
			if k <= 2 then t:SetHeight(1) else t:SetWidth(1) end
			t:SetColorTexture(LIT[1], LIT[2], LIT[3], 0.9)
			b.edges[k] = t
		end
		-- right of the name: "focus", then the raid mark (a fixed width: a hidden mark has no size to read)
		b.focus = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		b.focus:SetPoint("TOPRIGHT", -4, -2); b.focus:SetText("focus")
		b.mark = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		b.mark:SetSize(14, 12)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.name:SetPoint("TOPLEFT", 4, -2); b.name:SetPoint("RIGHT", b.mark, "LEFT", -2, 0)
		b.name:SetJustifyH("LEFT"); b.name:SetWordWrap(false)
		b.rows = {}
		O.blocks[i] = b
		return b
	end
	local function ORow(b, j)
		local r = b.rows[j]
		if r then return r end
		r = CreateFrame("StatusBar", nil, b)
		r:SetStatusBarTexture(BAR_TEX)
		r:SetPoint("TOPLEFT", b, "TOPLEFT", 4 + OB_ICON + 2, -(OB_HEAD + (j - 1) * OB_ROW))
		r:SetSize(OB_W - 8 - OB_ICON - 2, OB_ROW - 2)
		local rbg = r:CreateTexture(nil, "BACKGROUND"); rbg:SetAllPoints(r); rbg:SetColorTexture(1, 1, 1, 0.08)
		r.icon = b:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(OB_ICON - 1, OB_ICON - 1); r.icon:SetPoint("RIGHT", r, "LEFT", -2, 0)
		r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.label:SetPoint("LEFT", 3, 0); r.label:SetPoint("RIGHT", -30, 0)
		r.label:SetJustifyH("LEFT"); r.label:SetWordWrap(false)
		r.time = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		r.time:SetPoint("RIGHT", -3, 0)
		b.rows[j] = r
		return r
	end
	local function OText(left)
		if left < 10 then return ("%.1f"):format(left) end
		return tostring(math.ceil(left))
	end
	-- one block: the mob's name (marked when it is the target), its mark, its timers, soonest first
	local function OFill(b, mob, dots, now, isTarget, isFocus)
		if mob.hasLabel then b.name:SetText(mob.label) else b.name:SetText("?") end -- a hidden name is only shown
		if isTarget then b.name:SetTextColor(LIT[1], LIT[2], LIT[3]) else b.name:SetTextColor(0.85, 0.85, 0.85) end
		b.bg:SetColorTexture(isTarget and 0.12 or 0, isTarget and 0.1 or 0, 0, isTarget and 0.7 or 0.55)
		for _, t in ipairs(b.edges) do t:SetShown(isTarget and true or false) end
		b.focus:SetShown(isFocus and true or false)
		b.mark:ClearAllPoints()
		if isFocus then b.mark:SetPoint("RIGHT", b.focus, "LEFT", -2, 0) else b.mark:SetPoint("TOPRIGHT", -4, -2) end
		-- the mark's index may be hidden: formatted and shown, never tested
		local shown = false
		if mob.hasMark then shown = pcall(function() b.mark:SetText(MARK:format(mob.mark)) end) end
		if not shown then b.mark:SetText("") end
		table.sort(dots, function(a, c) return (a.at + a.dur) < (c.at + c.dur) end)
		for j, d in ipairs(dots) do
			local r = ORow(b, j)
			local left = math.max(0, d.dur - (now - d.at))
			r:SetMinMaxValues(0, d.dur); r:SetValue(left)
			local warn = left <= (ns.db.dotPulse or 0)
			r:SetStatusBarColor(warn and 1 or d.slot.r or 0.6, warn and 0.35 or d.slot.g or 0.45, warn and 0.2 or d.slot.b or 0.9, 0.9)
			r.icon:SetTexture(d.entry.icon or d.slot.icon or 134400)
			r.label:SetText(d.entry.name)
			r.time:SetText(OText(left))
			r:Show(); r.icon:Show()
		end
		for j = #dots + 1, #b.rows do b.rows[j]:Hide(); b.rows[j].icon:Hide() end
		b:SetHeight(OB_HEAD + #dots * OB_ROW + 3)
	end
	-- the keys a mob is filed under: its GUID, its plates, and "target:<n>" while it was the target
	-- then (n changes with every target change, so that one only ever joins the same target: the pull's
	-- GUID and the plate seen later). "name:" keys only time the pulse
	local function Strong(k) return not k:find("^name:") end
	local function Drop(mob)
		for k in pairs(mob.keys) do
			if O.mobs[k] == mob then O.mobs[k] = nil end
		end
		mob.gone = true
	end
	-- found under keys of two records (the GUID from the pull, a plate in the fight): one mob
	local function Merge(into, m)
		for sk, d in pairs(m.dots) do
			local have = into.dots[sk]
			if not have or have.at < d.at then into.dots[sk] = d end
		end
		for k in pairs(m.keys) do into.keys[k] = true; O.mobs[k] = into end
		if not into.hasLabel then into.label, into.hasLabel = m.label, m.hasLabel end
		if not into.hasMark and m.hasMark then into.mark, into.hasMark = m.mark, true end
		m.gone = true
	end
	function O.Find(id)
		local found
		for _, k in ipairs(id.keys) do
			local m = Strong(k) and O.mobs[k]
			if m and not m.gone and m ~= found then
				if found then Merge(found, m) else found = m end
			end
		end
		return found
	end
	local function AddKeys(mob, id)
		for _, k in ipairs(id.keys) do
			if Strong(k) then mob.keys[k] = true; O.mobs[k] = mob end
		end
		-- the label: a readable name over a hidden one; a hidden one is only ever stored and shown
		if id.name then mob.label, mob.hasLabel = id.name, true
		elseif id.hasLabel and not mob.hasLabel then mob.label, mob.hasLabel = id.label, true end
	end
	-- a new look at the target: a mob it already is learns its new keys (a nameplate that came)
	function O.Link(id)
		local mob = O.Find(id)
		if mob then AddKeys(mob, id) end
	end
	-- every unit we can see that is one of them: dead, it goes; else its raid mark is read
	local OUNITS = { "target", "mouseover", "focus" }
	for i = 1, 40 do OUNITS[#OUNITS + 1] = "nameplate" .. i end
	function O.Scan()
		if not next(O.order) then return end
		for _, u in ipairs(OUNITS) do
			local mob
			if u == "target" or u == "focus" then
				local id = u == "target" and TargetIdent() or FocusIdent()
				if not id.none then mob = O.Find(id) end
			else
				local g = Readable((Safe(UnitGUID, u)))
				if g then mob = O.mobs[g] end
				if mob and not mob.gone and u ~= "mouseover" then
					-- known by its GUID on a plate: it learns the plate too, for when the GUID hides
					local k = PlateKey(u)
					if O.mobs[k] == nil then mob.keys[k] = true; O.mobs[k] = mob end
				elseif not mob and plateKey[u] then mob = O.mobs[plateKey[u]] end
			end
			if mob and not mob.gone then
				local dead = Safe(UnitIsDead, u)
				if not ns.IsSecret(dead) and dead then Drop(mob)
				else
					-- GetRaidTargetIndex may hand back a hidden number: kept as a value, never tested
					local ok, m = pcall(GetRaidTargetIndex, u)
					if ok then
						if ns.IsSecret(m) then mob.mark, mob.hasMark = m, true
						elseif m ~= nil then mob.mark, mob.hasMark = m, true
						else mob.mark, mob.hasMark = nil, false end
					end
				end
			end
		end
	end
	function O.Draw(now)
		if not oframe and not (ns.unlocked or next(O.order)) then return end
		local f = OFrame()
		now = now or GetTime()
		O.Scan() -- also while hidden: a mob may die as your target, with nothing else shown
		local keep = {}
		for _, mob in ipairs(O.order) do
			if not mob.gone then
				for k, d in pairs(mob.dots) do if now - d.at >= d.dur then mob.dots[k] = nil end end
				if next(mob.dots) then keep[#keep + 1] = mob else Drop(mob) end
			end
		end
		O.order = keep
		local tid, fid = TargetIdent(), FocusIdent()
		local tmob = not tid.none and O.Find(tid) or nil
		local fmob = not fid.none and O.Find(fid) or nil
		O.targetMob = tmob
		local n, y = 0, 0
		local function Place(b)
			b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
			y = y + b:GetHeight() + 4
			b:Show()
		end
		if ns.db.dotOthers then
			-- oldest first, up to OB_MAX; the target always gets one of them
			local list = {}
			for _, mob in ipairs(keep) do
				if not mob.gone then list[#list + 1] = mob end
			end
			if #list > OB_MAX and tmob then
				local at
				for i, mob in ipairs(list) do if mob == tmob then at = i end end
				if at and at > OB_MAX then list[OB_MAX] = tmob end
			end
			for i = 1, math.min(#list, OB_MAX) do
				local mob = list[i]
				n = n + 1
				local dots = {}
				for _, d in pairs(mob.dots) do dots[#dots + 1] = d end
				local b = OBlock(n)
				b.mob = mob
				OFill(b, mob, dots, now, mob == tmob, mob == fmob)
				Place(b)
			end
		end
		if n == 0 and ns.unlocked then -- placing the frame: a sample block
			local dots = {}
			for i, slot in ipairs(ns.DotSlots()) do
				if i > 2 then break end
				dots[#dots + 1] = { at = now - 4 * i, dur = slot.duration or 18, entry = slot.cur or slot.members[1], slot = slot }
			end
			if #dots > 0 then
				n = 1
				local b = OBlock(1)
				b.mob = nil
				OFill(b, { label = "Your mobs", hasLabel = true }, dots, now, true, false)
				Place(b)
			end
		end
		for i = n + 1, #O.blocks do O.blocks[i]:Hide(); O.blocks[i].mob = nil end
		f:SetHeight(math.max(20, y - 4))
		f:SetShown(n > 0)
	end
	-- a DoT cast on the mob `id` names (a GUID or a plate key among its keys)
	function O.Cast(id, slot, entry, now)
		local mob = O.Find(id)
		if not mob then
			mob = { dots = {}, keys = {} }
			O.order[#O.order + 1] = mob
		end
		AddKeys(mob, id)
		mob.dots[slot.key] = { at = now, dur = Duration(entry), entry = entry, slot = slot }
		O.Draw(now)
	end
	-- a nameplate went (out of range, or dead) or came (a new mob on that token). Gone alive: its
	-- key is unlinked, and that mob's bars just run out (it can't be told apart from a new one)
	function O.Plate(token, removed)
		local k = plateKey[token]
		local mob = k and O.mobs[k]
		if removed and mob then
			local dead = Safe(UnitIsDead, token)
			if not ns.IsSecret(dead) and dead then Drop(mob)
			else O.mobs[k] = nil; mob.keys[k] = nil end
		end
		plateKey[token] = nil
		tIdent, fIdent = nil, nil
	end
	function O.Clear()
		for _, mob in ipairs(O.order) do mob.gone = true end
		wipe(O.mobs); wipe(O.order)
		O.Draw()
	end
	-- "Can be minimized" (93): off, neither frame minimizes, one that is comes back, and their clicks
	-- go through to the world; switched, the mouse rules are applied again
	local function RestoreMinimized()
		for _, f in ipairs({ { frame, "dotPoint" }, { oframe, "dotOthersPoint" } }) do
			local fr, key = f[1], f[2]
			if ns.db.minimized and ns.db.minimized[key] then
				-- not made yet (the mobs frame comes with the first DoT): forget the flag, so it is born shown
				if fr and fr.Restore then fr:Restore() elseif not fr then ns.db.minimized[key] = nil end
			end
		end
	end
	function O.ApplyMinimizable()
		if not CanMinimize() then RestoreMinimized() end
		if oframe then pcall(lib.CardMouse, ns, oframe) end
		if frame then frame.vis = nil; Update() end -- SetVisible applies the mouse rules again
	end
	local baseUpdate = Update
	Update = function()
		if not CanMinimize() then RestoreMinimized() end
		baseUpdate()
		O.Draw(GetTime())
	end
	M.Update = Update
	ns.DotRefresh = Update

	local ev = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
		"SPELLS_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_FOCUS_CHANGED" }) do
		pcall(ev.RegisterEvent, ev, e)
	end
	for _, e in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT" }) do
		if not pcall(ev.RegisterUnitEvent, ev, e, "player") then pcall(ev.RegisterEvent, ev, e) end
	end
	pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "target")
	-- nameplates come and go (93): a token passes to another mob, and a mob seen dead goes
	pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_ADDED")
	pcall(ev.RegisterEvent, ev, "NAME_PLATE_UNIT_REMOVED")
	-- learn each debuff's real duration while the target's auras can be read (in the open world;
	-- hidden in instance combat): stored by name, used from the next layout out of combat (87)
	local function Learn()
		if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
		local names = {}
		for _, slot in ipairs(slots) do for _, e in ipairs(slot.members) do names[e.name] = true end end
		for i = 1, 40 do
			local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL|PLAYER")
			if not ok or a == nil or ns.IsSecret(a) then return end
			local n, d = a.name, a.duration
			if ns.IsSecret(n) or ns.IsSecret(d) then return end
			if n and names[n] and type(d) == "number" and d > 0 then
				d = math.floor(d + 0.5)
				ns.db.dotDur = ns.db.dotDur or {}
				if ns.db.dotDur[n] ~= d then ns.db.dotDur[n] = d; W.durChanged = true end
			end
		end
	end
	ev:SetScript("OnEvent", function(_, event, unit, a2, a3)
		if not ns.db then return end
		if event == "UNIT_AURA" then
			pcall(Learn)
			if W.durChanged and not InCombatLockdown() then W.durChanged = nil; Update() end
			return
		end
		if event == "NAME_PLATE_UNIT_ADDED" or event == "NAME_PLATE_UNIT_REMOVED" then
			if type(unit) == "string" and not ns.IsSecret(unit) then O.Plate(unit, event == "NAME_PLATE_UNIT_REMOVED") end
			return
		end
		if event == "UNIT_SPELLCAST_SENT" then -- unit, target name, cast GUID, spell ID
			if not ns.IsSecret(unit) and unit == "player" and frame then ns.DotSent(a3, a2) end
			return
		end
		if event == "UNIT_SPELLCAST_SUCCEEDED" then -- unit, cast GUID, spell ID
			if ns.IsSecret(unit) or unit ~= "player" or not frame then return end
			if ns.IsSecret(a3) then Note("a cast with a hidden spell ID: dropped") return end
			ns.DotCast(a3, a2)
			return
		end
		if event == "PLAYER_TARGET_CHANGED" then TargetChanged(); Retarget() end
		if event == "PLAYER_FOCUS_CHANGED" then fIdent = nil; O.Draw(GetTime()) return end
		if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then tIdent, fIdent = nil, nil end -- the GUID may hide or show
		if event == "PLAYER_REGEN_ENABLED" then
			RetryOff()
			O.Clear() -- the fight is over: its mobs are dead or reset
			for _, slot in ipairs(slots) do slot.casts = nil end
			wipe(sent)
		end
		if event == "SPELLS_CHANGED" or event == "PLAYER_ENTERING_WORLD"
			or (event == "PLAYER_REGEN_ENABLED" and W.scanLater) then ScanBook() end
		Update()
	end)
	-- a target dying or turning friendly sends no target event: look again a few times a second
	local tick = 0
	ev:SetScript("OnUpdate", function(_, dt)
		tick = tick + dt
		if tick < 0.2 or not frame or not ns.db then return end
		tick = 0
		if ns.unlocked or not ns.db.dots or not W.native then return end
		RetryOff()
		local show = ns.InCombat() and HostileTarget()
		SetVisible(show and true or false)
		local now = GetTime()
		for _, slot in ipairs(slots) do
			if show and slot.index then Pulse(slot, now)
			elseif slot.pulse and slot.pulse:IsPlaying() then slot.pulse:Stop(); slot.flash:Hide() end
		end
	end)
end
