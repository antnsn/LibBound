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
--       duration = 18,             -- seconds, or { [id] = seconds } per rank (timelines, the pulse)
--       color = { 0.6, 0.3, 0.9 }, -- optional: the bar's colour (85); else the class colour
--       castIDs = { ... },         -- optional: casts that put it on (default: ids)
--       talent = 18265,            -- optional: shown only when this spell is known
--       default = false,           -- optional: its switch starts off
--       group = "curse", groupName = "Curses", -- optional: one at a time; entries sharing a group share
--                                  -- one slot (settings dot_<group>), named by the last one you cast
--     }, ... }, { default = false }) -- opts.default = false: the whole feature starts off (Lightbound)
-- Settings: dots (on), dotLook ("bars" | "timelineH" | "timelineV"), dotPulse (3 s, 0 = off), dotPoint.
-- One movable frame <Addon>Dots, shown in combat with a hostile living target (a hidden answer counts
-- as yes), and while frames are unlocked. In combat it shows and hides by alpha: the game's
-- containers inside it may hold hidden values. A debuff you haven't put on shows as a dim slot.
-- Built out of combat only (a /reload in combat waits). No AuraContainer: ns.dotWatchNative == false.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end

local ICON, ROW_H, BAR_W, GAP = 18, 18, 150, 2 -- ICON: the look's icon size, set by Layout (87)
local BAR_ICON, TL_ICON = 18, 24 -- bars keep 18; timeline icons are bigger (87)
local STRIP, SCALE = 200, 30 -- timeline: length in px for SCALE seconds; SCALE: set by Layout (89)
local MAX_SCALE = 60 -- the longest the timeline stretches to; a longer debuff runs past its end
local RECENT = 300 -- seconds a cast counts toward the timeline's length (90)
local LANE, TRAIL = 30, 3 -- timeline (88): each debuff its own lane; the comet's tail behind the icon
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

-- a two-colour fade on a texture (Card.lua's way: SetGradient, else the old SetGradientAlpha)
local function Fade(tex, vertical, r, g, b, a0, a1)
	local o = vertical and "VERTICAL" or "HORIZONTAL"
	tex:SetVertexColor(1, 1, 1, 1)
	if CreateColor and pcall(tex.SetGradient, tex, o, CreateColor(r, g, b, a0), CreateColor(r, g, b, a1)) then return true end
	return pcall(tex.SetGradientAlpha, tex, o, r, g, b, a0, r, g, b, a1)
end

-- the comet's tail (88): clear at now (the fill's start), the debuff's colour at the icon
local function Tail(tex, slot, vertical)
	local r, g, b = slot.r or 0.6, slot.g or 0.45, slot.b or 0.9
	if not Fade(tex, vertical, r, g, b, 0, 0.95) then tex:SetVertexColor(r, g, b, 0.6) end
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
	local O = { mobs = {}, order = {}, blocks = {} } -- your other mobs (92): filled further down
	W.others = O

	ns.defaults.dots = opts.default ~= false
	ns.defaults.dotLook = "bars"
	ns.defaults.dotPulse = 3
	ns.defaults.dotPoint = { "CENTER", "UIParent", "CENTER", 0, -180 }
	ns.defaults.dotOthers = opts.default ~= false
	ns.defaults.dotOthersPoint = { "CENTER", "UIParent", "CENTER", 240, -180 }
	for _, slot in ipairs(slots) do ns.defaults["dot_" .. slot.key] = slot.default ~= false end

	local frame

	local function KnownMember(slot, e)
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
		-- what the game said the debuff lasts, when it could be read (Forever's differ from Classic's;
		-- the timeline's icons sit wrong on its scale otherwise) (87)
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
		if slot.marker then pcall(slot.marker.SetTexture, slot.marker, slot.icon or 134400) end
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

	local SetUp, PlaceBar, CastOnTarget, RetryOff, PlaceScale

	-- the game shows or hides the aura's button, and with it our bar, icon, seconds and marker: they
	-- live inside it (the client drives only what the button owns, and in combat it refuses every call
	-- from us into that subtree, since 84). Lua only notes it, for the pulse and the parked icon.
	function SetUp(slot, up)
		slot.up = up
		if slot.parked then slot.parked:SetAlpha(up and 0 or 1) end
	end

	-- where the button goes for the look, and its bar with it. Out of combat only (a refusal is
	-- caught by the caller). Bars: the button over the row's icon, the bar along the lane. Timelines:
	-- the button at "now" on the strip; the bar runs out from there, its length duration / SCALE of
	-- the strip, so the end of the fill the game drains sits at the time left and the icon rides it.
	-- A clip of the strip's length inside the button cuts a longer one; a marker sits past its end.
	function PlaceBar(slot, i)
		local sb, ab, clip = slot.bar, slot.button, slot.clip
		if not sb then return end
		local look = ns.db and ns.db.dotLook or "bars"
		local tex = sb:GetStatusBarTexture()
		ab:ClearAllPoints(); clip:ClearAllPoints(); sb:ClearAllPoints()
		slot.timeText:ClearAllPoints()
		slot.flash:ClearAllPoints()
		if look == "bars" then
			ab:SetAllPoints(slot.iconTex)
			-- the clip spans icon and lane: the icon (a texture of the bar) sits on the button
			clip:SetPoint("LEFT", ab, "LEFT"); clip:SetSize(ICON + GAP + BAR_W, ICON)
			sb:SetOrientation("HORIZONTAL")
			sb:SetPoint("LEFT", clip, "LEFT", ICON + GAP, 0); sb:SetSize(BAR_W, ICON)
			-- an even fade clears a timeline's tail (88)
			if tex and not Fade(tex, false, slot.r or 0.6, slot.g or 0.45, slot.b or 0.9, 0.9, 0.9) then
				tex:SetVertexColor(slot.r or 0.6, slot.g or 0.45, slot.b or 0.9, 0.9)
			end
			slot.mover:ClearAllPoints(); slot.mover:SetAllPoints(ab); slot.mover:Show()
			if _G.GameFontHighlightSmallOutline then slot.timeText:SetFontObject(_G.GameFontHighlightSmallOutline) end
			slot.marker:Hide()
			slot.timeText:SetPoint("RIGHT", clip, "RIGHT", -4, 0)
			slot.flash:SetAllPoints(slot.row)
			return
		end
		local strip, vertical = W.strip, look == "timelineV"
		local len = STRIP * slot.duration / SCALE
		local lane = (i - 0.5) * LANE -- the centre of this debuff's own lane, from the strip's top / left (88)
		local zone = ICON + STRIP * (ns.db.dotPulse or 0) / SCALE -- the pulse lights the last seconds' stretch
		ab:SetSize(ICON, ICON)
		-- the fill the game drains is a comet's tail (88): its colour strong at the icon, gone at now
		if tex then Tail(tex, slot, vertical) end
		slot.mover:ClearAllPoints(); slot.marker:ClearAllPoints()
		if vertical then
			ab:SetPoint("BOTTOM", strip, "BOTTOMLEFT", lane, 0)
			clip:SetPoint("BOTTOM", ab, "BOTTOM"); clip:SetSize(ICON, STRIP + ICON)
			sb:SetOrientation("VERTICAL")
			sb:SetPoint("BOTTOM", clip, "BOTTOM", 0, ICON / 2); sb:SetSize(TRAIL, len)
			slot.mover:SetPoint("CENTER", tex, "TOP")
			slot.marker:SetPoint("BOTTOM", clip, "TOP", 0, 3)
			slot.flash:SetPoint("BOTTOM", strip, "BOTTOMLEFT", lane, 0); slot.flash:SetSize(LANE - 2, zone)
		else
			ab:SetPoint("LEFT", strip, "TOPLEFT", 0, -lane)
			clip:SetPoint("LEFT", ab, "LEFT"); clip:SetSize(STRIP + ICON, ICON)
			sb:SetOrientation("HORIZONTAL")
			sb:SetPoint("LEFT", clip, "LEFT", ICON / 2, 0); sb:SetSize(len, TRAIL)
			slot.mover:SetPoint("CENTER", tex, "RIGHT")
			slot.marker:SetPoint("LEFT", clip, "RIGHT", 3, 0)
			slot.flash:SetPoint("LEFT", strip, "TOPLEFT", 0, -lane); slot.flash:SetSize(zone, LANE - 2)
		end
		slot.mover:SetSize(ICON, ICON); slot.marker:SetSize(ICON - 4, ICON - 4); slot.mover:Show()
		if _G.GameFontHighlightOutline then slot.timeText:SetFontObject(_G.GameFontHighlightOutline) end -- bigger on the bigger icon
		slot.marker:SetShown(slot.duration > SCALE)
		slot.timeText:SetPoint("CENTER", slot.mover, "CENTER") -- on the icon: inside the clip's height
	end

	-- timelines: a debuff missing on the target is a dim icon parked just before "now", outside the
	-- strip. It needs no button from the game, which may come only when the debuff first does.
	local function PlaceParked(slot, i)
		local look = ns.db.dotLook or "bars"
		-- only while placing the frame (87): the game's show/hide never reached us, so they stayed dim under live icons
		if look == "bars" or not i or not ns.unlocked then
			if slot.parked then slot.parked:Hide() end
			return
		end
		if not slot.parked then
			slot.parked = frame:CreateTexture(nil, "ARTWORK")
			slot.parked:SetSize(ICON - 4, ICON - 4); slot.parked:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			slot.parked:SetDesaturated(true); slot.parked:SetVertexColor(0.6, 0.6, 0.6)
		end
		local strip = W.strip
		slot.parked:SetTexture(slot.icon or 134400); slot.parked:SetSize(ICON - 4, ICON - 4)
		slot.parked:ClearAllPoints()
		if look == "timelineV" then slot.parked:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", (i - 1) * (ICON - 3), -3)
		else slot.parked:SetPoint("TOPRIGHT", strip, "TOPLEFT", -3, -(i - 1) * (ICON - 3)) end
		slot.parked:SetAlpha(slot.up and 0 or 1)
		slot.parked:Show()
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
		local marker = ab:CreateTexture(nil, "OVERLAY")
		marker:SetSize(ICON - 4, ICON - 4); marker:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		marker:SetTexture(slot.icon or 134400)
		ab:SetDurationBar(sb, { direction = Enum.StatusBarTimerDirection.RemainingTime })
		-- the seconds, written by the game; a refused binding leaves the bar without a number
		-- in the clip, so a debuff past the strip's end shows no stray number
		local textHost = CreateFrame("Frame", nil, clip)
		textHost:SetAllPoints(clip); textHost:SetFrameLevel(sb:GetFrameLevel() + 3)
		local fs = textHost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
		local opts = { textFormatter = TimeFormatter() }
		local okT, errT = pcall(ab.SetDurationText, ab, fs, opts)
		if not okT and opts.textFormatter then okT, errT = pcall(ab.SetDurationText, ab, fs, {}) end
		if not okT then fs:Hide(); slot.timeErr = tostring(errT) end
		slot.timeText, slot.timeBound = fs, okT and true or false
		slot.bar, slot.button, slot.mover, slot.watch = sb, ab, mover, watch
		slot.clip, slot.marker, slot.iconBound = clip, marker, okI and true or false
		slot.bound = true
		PlaceBar(slot, slot.index or 1)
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
		-- the pulse near the end: a flash over the row (bars) or around the icon (timelines)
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
		local strip = CreateFrame("Frame", nil, frame)
		strip:SetClipsChildren(true)
		local sbg = strip:CreateTexture(nil, "BACKGROUND")
		sbg:SetAllPoints(strip); sbg:SetTexture(BAR_TEX)
		W.strip, W.scalePx = strip, STRIP
		-- the scale (89): a quiet ruler on one side (a notch every 5 s, three labels), a faint
		-- ground from now to the far end, a sharp line at now. Ours, outside the game's buttons
		local deco = { bg = sbg, ticks = {}, labels = {} }
		for s = 5, MAX_SCALE, 5 do
			local t = strip:CreateTexture(nil, "BORDER")
			deco.ticks[#deco.ticks + 1] = { tex = t, s = s }
		end
		deco.axis = strip:CreateTexture(nil, "BORDER")
		deco.axis:SetColorTexture(1, 1, 1, 0.3)
		deco.now = strip:CreateTexture(nil, "ARTWORK", nil, 1)
		deco.now:SetColorTexture(1, 0.85, 0.35, 0.95)
		for k = 1, 3 do
			local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
			fs:SetAlpha(0.75); deco.labels[k] = fs
		end
		W.deco = deco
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
		ns.MakeMovable(frame, "dotPoint")
		frame.fadeOnly = true -- holds the game's containers: minimizing fades it in combat, never Hide (Card.lua)
		ns.ApplyPoint(frame, "dotPoint")
	end

	-- the timeline's scale: "now" sits ICON / 2 in from the strip's start (where the game's bar
	-- begins), t seconds STRIP * t / SCALE further on. SCALE fits the longest debuff shown (89).
	-- Labels outside the strip (it clips). Corner anchors only: "LEFT" is a side's middle (86)
	function PlaceScale(look)
		local d, strip = W.deco, W.strip
		if not d then return end
		local on, vertical = look ~= "bars", look == "timelineV"
		local function At(s) return ICON / 2 + STRIP * s / SCALE end
		local far = At(SCALE) + ICON / 2
		-- the ground: from now to the far end, fading out
		d.bg:ClearAllPoints(); d.bg:SetShown(on)
		if vertical then
			d.bg:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 0, At(0)); d.bg:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, far)
		else
			d.bg:SetPoint("TOPLEFT", strip, "TOPLEFT", At(0), 0); d.bg:SetPoint("BOTTOMRIGHT", strip, "BOTTOMLEFT", far, 0)
		end
		if not Fade(d.bg, vertical, 0, 0, 0, 0.45, 0.05) then d.bg:SetVertexColor(0, 0, 0, 0.3) end
		-- now
		d.now:ClearAllPoints(); d.now:SetShown(on)
		if vertical then
			d.now:SetPoint("LEFT", strip, "BOTTOMLEFT", 0, At(0)); d.now:SetPoint("RIGHT", strip, "BOTTOMRIGHT", 0, At(0)); d.now:SetHeight(2)
		else
			d.now:SetPoint("TOP", strip, "TOPLEFT", At(0), 0); d.now:SetPoint("BOTTOM", strip, "BOTTOMLEFT", At(0), 0); d.now:SetWidth(2)
		end
		-- the ruler: on the right (up) or along the bottom (across)
		d.axis:ClearAllPoints(); d.axis:SetShown(on)
		if vertical then
			d.axis:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", 0, At(0)); d.axis:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, At(SCALE)); d.axis:SetWidth(1)
		else
			d.axis:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", At(0), 0); d.axis:SetPoint("BOTTOMRIGHT", strip, "BOTTOMLEFT", At(SCALE), 0); d.axis:SetHeight(1)
		end
		local step = SCALE > 30 and 10 or 5
		for _, t in ipairs(d.ticks) do
			local tex, show = t.tex, on and t.s <= SCALE and t.s % step == 0
			tex:ClearAllPoints(); tex:SetShown(show and true or false)
			if show then
				local major = t.s % (step * 2) == 0 or t.s == SCALE
				tex:SetColorTexture(1, 1, 1, major and 0.5 or 0.25)
				if vertical then tex:SetPoint("RIGHT", strip, "BOTTOMRIGHT", 0, At(t.s)); tex:SetSize(major and 5 or 3, 1)
				else tex:SetPoint("BOTTOM", strip, "BOTTOMLEFT", At(t.s), 0); tex:SetSize(1, major and 5 or 3) end
			end
		end
		local marks = { 0, math.floor(SCALE / 2 + 0.5), SCALE }
		for k, fs in ipairs(d.labels) do
			fs:ClearAllPoints(); fs:SetShown(on); fs:SetText(tostring(marks[k]))
			if vertical then fs:SetPoint("LEFT", strip, "BOTTOMRIGHT", 3, At(marks[k]))
			else fs:SetPoint("TOP", strip, "BOTTOMLEFT", At(marks[k]), -2) end
		end
	end

	-- out of combat: rows for the bars; for a timeline the rows stay (their containers live in them)
	-- but turn invisible, and the strip shows
	local function Layout()
		local look = ns.db.dotLook or "bars"
		local bars = look == "bars"
		ICON = bars and BAR_ICON or TL_ICON
		local list = ns.DotSlots()
		-- the timeline fits what you use (91): the debuffs cast in the last 5 minutes; nothing lately,
		-- the ones up to 30 s, so a long one you don't use (a 60 s Vampiric Embrace) doesn't stretch
		-- it. Steps of 5 s, 10 to 60. Set out of combat only (the game's buttons are locked in it)
		local now, longest, recent = GetTime(), 0, false
		for _, slot in ipairs(list) do
			if slot.castAt and now - slot.castAt < RECENT then recent = true; longest = math.max(longest, slot.duration or 0) end
		end
		if not recent then
			for _, slot in ipairs(list) do
				if (slot.duration or 0) <= 30 then longest = math.max(longest, slot.duration or 0) end
			end
		end
		if longest == 0 then for _, slot in ipairs(list) do longest = math.max(longest, slot.duration or 0) end end
		SCALE = math.min(MAX_SCALE, math.max(10, math.ceil(longest / 5) * 5))
		W.scaleSec = SCALE
		local shown = {}
		for i, slot in ipairs(list) do shown[slot] = i end
		local y = 0
		for _, slot in ipairs(slots) do
			slot.row:SetShown(shown[slot] and true or false)
			-- timelines: the row's own look goes, the row stays (it holds the game's button)
			slot.bg:SetShown(bars); slot.iconTex:SetShown(bars); slot.over:SetShown(bars)
			slot.index = shown[slot]
			if shown[slot] then
				slot.row:ClearAllPoints()
				slot.row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
				y = y + ROW_H + GAP
				pcall(PlaceBar, slot, shown[slot])
				PlaceParked(slot, shown[slot])
			else
				PlaceParked(slot, nil)
			end
		end
		-- unlocked: sample icons spread along the strip, so the timeline can be placed
		for _, slot in ipairs(slots) do
			local i = shown[slot]
			if i and not bars then
				if not slot.sampleIcon then
					slot.sampleIcon = W.strip:CreateTexture(nil, "ARTWORK")
					slot.sampleIcon:SetSize(ICON, ICON); slot.sampleIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				end
				local at, lane = ICON / 2 + STRIP * i / (#list + 1), (i - 0.5) * LANE
				slot.sampleIcon:SetTexture(slot.icon or 134400); slot.sampleIcon:SetSize(ICON, ICON)
				slot.sampleIcon:ClearAllPoints()
				if look == "timelineV" then slot.sampleIcon:SetPoint("CENTER", W.strip, "BOTTOMLEFT", lane, at)
				else slot.sampleIcon:SetPoint("CENTER", W.strip, "TOPLEFT", at, -lane) end
			end
			if slot.sampleIcon then slot.sampleIcon:SetShown((i and not bars and ns.unlocked) and true or false) end
		end
		local strip = W.strip
		strip:SetShown(not bars)
		strip:ClearAllPoints()
		if bars then strip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT") end
		local thick = math.max(1, #list) * LANE -- a lane per debuff (88)
		local parked = math.max(1, #list) * (ICON - 3) -- room for the parked icons before "now"
		if look == "timelineV" then
			strip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, ICON)
			strip:SetSize(thick, STRIP + ICON)
			frame:SetSize(math.max(thick + 18, parked), STRIP + ICON * 3) -- 18: the labels
		elseif look == "timelineH" then
			strip:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", ICON, 12) -- 12: the labels below
			strip:SetSize(STRIP + ICON, thick)
			frame:SetSize(STRIP + ICON * 3, math.max(thick, parked) + 12)
		else
			frame:SetSize(ICON + GAP + BAR_W, math.max(ROW_H, y - GAP))
		end
		PlaceScale(look)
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
			slot.sample:SetShown((ns.unlocked and (ns.db.dotLook or "bars") == "bars") and true or false)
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
		if slot.marker then pcall(slot.marker.SetTexture, slot.marker, slot.icon or 134400) end
		if slot.parked then slot.parked:SetTexture(slot.icon or 134400) end
		-- in combat the client may refuse changes to a bar it drains: keep going (since 83)
		if slot.bar and slot.index then pcall(PlaceBar, slot, slot.index) end
	end

	-- your casts, per target (its GUID when readable, else one shared key): the pulse counts from them
	local function TargetKey()
		local g = Safe(UnitGUID, "target")
		if ns.IsSecret(g) or g == nil then return "?" end -- secrecy first: comparing a secret errors
		return g
	end
	-- where a cast was sent (UNIT_SPELLCAST_SENT names it): the target then, or another mob by name
	-- (mouseover, focus). Kept per cast GUID until it lands.
	local sent, sentName = {}, {}
	local function SentKey(name)
		if ns.IsSecret(name) or name == nil or name == "" then return TargetKey() end
		-- the mob it went to, by GUID when readable: the mouseover or focus of that name, unless it
		-- is the target. Same name as the target but another mob: can't be told apart, so no timer.
		local cur = Safe(UnitName, "target")
		local curKnown = not ns.IsSecret(cur)
		local targetMatch = not curKnown or cur == name
		for _, u in ipairs({ "mouseover", "focus" }) do
			local n = Safe(UnitName, u)
			if not ns.IsSecret(n) and n == name then
				local same = Safe(UnitIsUnit, u, "target")
				if ns.IsSecret(same) then return "ambiguous" end
				if not same then
					if targetMatch then return "ambiguous" end -- the target has that name too
					local g = Safe(UnitGUID, u)
					if not ns.IsSecret(g) and g ~= nil then return g end
					return "name:" .. name
				end
			end
		end
		if targetMatch then return TargetKey() end
		return "name:" .. name
	end
	function ns.DotSent(castGUID, name)
		if ns.IsSecret(castGUID) or castGUID == nil then return end
		sent[castGUID] = SentKey(name)
		sentName[castGUID] = (not ns.IsSecret(name) and name ~= "") and name or nil
	end
	function ns.DotCast(id, castGUID)
		local key, name
		if not ns.IsSecret(castGUID) and castGUID ~= nil then
			key, name = sent[castGUID], sentName[castGUID]
			sent[castGUID], sentName[castGUID] = nil, nil
		end
		local hit = castMap[id]
		if not hit then return end
		local slot = hit.slot
		slot.casts = slot.casts or {}
		local now = GetTime()
		-- per target: when, and which member (a group's members last differently long)
		local here = TargetKey()
		key = key or here
		slot.casts[key] = { at = now, entry = hit.entry }
		slot.castAt, slot.castID = now, id
		if key == here and not name then
			local n = Safe(UnitName, "target")
			if not ns.IsSecret(n) then name = n end
		end
		if O.Cast then O.Cast(key, slot, hit.entry, now, name) end
		-- only a cast on the current target changes what its slot shows (others wait for Retarget)
		if key == here and slot.cast ~= hit.entry then Relabel(slot, hit.entry) end
	end

	-- your last cast of this slot on the current target (by GUID, or by name when it was sent at a
	-- mouseover or focus before that mob became the target)
	function CastOnTarget(slot)
		if not slot.casts then return nil end
		local rec = slot.casts[TargetKey()]
		if not rec then
			local n = Safe(UnitName, "target")
			if not ns.IsSecret(n) and n ~= nil then rec = slot.casts["name:" .. n] end
		end
		return rec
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
		ns.Print(("DoT timers: native %s, look %s, on %s"):format(tostring(W.native), tostring(ns.db.dotLook), tostring(ns.db.dots)))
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
	end

	local LOOKS = { "Bars", "Timeline across", "Timeline up" }
	local LOOK_KEY = { Bars = "bars", ["Timeline across"] = "timelineH", ["Timeline up"] = "timelineV" }
	local LOOK_NAME = { bars = "Bars", timelineH = "Timeline across", timelineV = "Timeline up" }
	function ns.DotWatchOptions(p, UI)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dots", "Show DoT timers",
			"Your debuffs on your target with the time left, in combat. The game draws the timers, also in dungeons.",
			function() Update() end)) + 6)
		p:Add(select(2, UI.Cycle(p, p.y, "Look", LOOKS,
			function() return LOOK_NAME[ns.db.dotLook] or "Bars" end,
			function(v) ns.db.dotLook = LOOK_KEY[v] or "bars"; Update() end,
			function() return ns.db.dotLook == "bars" and "one bar per debuff"
				or "one strip from now to your longest DoT; each icon slides toward now" end)) + 2)
		p:Add(select(2, UI.Slider(p, p.y, "Pulse in the last", "dotPulse", 0, 10, 1, " s")) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dotOthers", "Show your other mobs",
			"A frame of its own: every other mob you put a DoT on, with a timer per DoT counted from your cast. Outdoors (in dungeons the game hides which mob is which).",
			function() O.Draw(GetTime()) end)) + 6)
		for _, slot in ipairs(slots) do
			p:Add(select(2, UI.DBToggle(p, 0, p.y, UI.CONTENT_W, "dot_" .. slot.key, slot.label,
				#slot.members > 1 and "One at a time: the slot shows the one you cast last." or "",
				function() Update() end)) + 6)
		end
	end

	-- Your other mobs (92) -------------------------------------------------------------------
	-- A frame of its own (<Addon>DotOthers, settings dotOthers, dotOthersPoint): a block per mob you
	-- put a DoT on that isn't your target, a bar per DoT counting down from your cast (your own casts
	-- are never hidden; the duration is the learned one). Outdoors only for now: a mob is known by
	-- its GUID, which Forever hides in instances ("?" casts are not kept). Plain frames of ours, so
	-- they update freely in combat. A mob goes when it dies (seen on target, mouseover, focus or a
	-- nameplate), when its last timer runs out, and when the fight ends.
	local OB_W, OB_ICON, OB_ROW, OB_HEAD, OB_MAX = 180, 14, 15, 15, 6
	local oframe
	local function OFrame()
		if oframe then return oframe end
		oframe = CreateFrame("Frame", ns.addonName .. "DotOthers", UIParent)
		oframe:SetSize(OB_W, 40); oframe:SetFrameStrata("LOW")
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
		local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(b); bg:SetColorTexture(0, 0, 0, 0.55)
		b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		b.name:SetPoint("TOPLEFT", 4, -2); b.name:SetPoint("TOPRIGHT", -4, -2)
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
	-- one block: its name and its timers, soonest to run out first
	local function OFill(b, name, dots, now)
		b.name:SetText(name or "?")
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
	-- dead mobs go: any unit we can see that is one of them
	local OUNITS = { "target", "mouseover", "focus" }
	for i = 1, 40 do OUNITS[#OUNITS + 1] = "nameplate" .. i end
	function O.Reap()
		if not next(O.mobs) then return end
		for _, u in ipairs(OUNITS) do
			local g = Safe(UnitGUID, u)
			if g ~= nil and not ns.IsSecret(g) and O.mobs[g] then
				local dead = Safe(UnitIsDead, u)
				if not ns.IsSecret(dead) and dead then
					O.mobs[g] = nil
				end
			end
		end
	end
	function O.Draw(now)
		if not oframe and not (ns.unlocked or next(O.mobs)) then return end
		local f = OFrame()
		now = now or GetTime()
		O.Reap() -- also while hidden: a mob may die as your target, with nothing else shown
		local here, keep = TargetKey(), {}
		for _, key in ipairs(O.order) do
			local mob = O.mobs[key]
			if mob then
				for k, d in pairs(mob.dots) do if now - d.at >= d.dur then mob.dots[k] = nil end end
				if next(mob.dots) then keep[#keep + 1] = key else O.mobs[key] = nil end
			end
		end
		O.order = keep
		local n, y = 0, 0
		local function Place(b)
			b:ClearAllPoints(); b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
			y = y + b:GetHeight() + 4
			b:Show()
		end
		if ns.db.dotOthers then
			for _, key in ipairs(keep) do
				if key ~= here and n < OB_MAX then
					n = n + 1
					local mob, dots = O.mobs[key], {}
					for _, d in pairs(mob.dots) do dots[#dots + 1] = d end
					local b = OBlock(n)
					OFill(b, mob.name, dots, now)
					Place(b)
				end
			end
		end
		if n == 0 and ns.unlocked then -- placing the frame: a sample block
			local dots = {}
			for i, slot in ipairs(ns.DotSlots()) do
				if i > 2 then break end
				dots[#dots + 1] = { at = now - 4 * i, dur = slot.duration or 18, entry = slot.cur or slot.members[1], slot = slot }
			end
			if #dots > 0 then n = 1; OFill(OBlock(1), "Your other mobs", dots, now); Place(O.blocks[1]) end
		end
		for i = n + 1, #O.blocks do O.blocks[i]:Hide() end
		f:SetHeight(math.max(20, y - 4))
		f:SetShown(n > 0)
	end
	function O.Cast(key, slot, entry, now, name)
		if key == nil or key == "?" or key == "ambiguous" then return end
		local mob = O.mobs[key]
		if not mob then
			mob = { dots = {} }
			O.mobs[key] = mob
			O.order[#O.order + 1] = key
		end
		if name then mob.name = name end
		mob.dots[slot.key] = { at = now, dur = Duration(entry), entry = entry, slot = slot }
		O.Draw(now)
	end
	function O.Clear()
		wipe(O.mobs); wipe(O.order)
		O.Draw()
	end
	local baseUpdate = Update
	Update = function() baseUpdate(); O.Draw(GetTime()) end
	M.Update = Update
	ns.DotRefresh = Update

	local ev = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
		"SPELLS_CHANGED", "PLAYER_ENTERING_WORLD" }) do
		pcall(ev.RegisterEvent, ev, e)
	end
	for _, e in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT" }) do
		if not pcall(ev.RegisterUnitEvent, ev, e, "player") then pcall(ev.RegisterEvent, ev, e) end
	end
	pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "target")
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
		if event == "UNIT_SPELLCAST_SENT" then -- unit, target name, cast GUID, spell ID
			if not ns.IsSecret(unit) and unit == "player" and frame then ns.DotSent(a3, a2) end
			return
		end
		if event == "UNIT_SPELLCAST_SUCCEEDED" then -- unit, cast GUID, spell ID
			if not ns.IsSecret(unit) and unit == "player" and not ns.IsSecret(a3) and frame then
				ns.DotCast(a3, a2)
				-- a pull cast out of combat: the timeline may grow to fit it before the fight (91)
				if not InCombatLockdown() and (ns.db.dotLook or "bars") ~= "bars" then Update() end
			end
			return
		end
		if event == "PLAYER_TARGET_CHANGED" then Retarget() end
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
