-- LibBound Stats: a small panel beside the character sheet with the stats your class and spec
-- gear for, so it is never empty the first time it opens. Every Bound addon gets it
-- (Bound:NewAddon); an addon turns it off with { stats = false }. The class addon names the rows
-- per spec:
--   ns.StatPresets({
--     { key = "fire", name = "Fire", tree = 2, rows = { "spellhit", "spFire", "scrit", "int" } },
--     { key = "bear", name = "Bear", tree = 2, when = function() return inBearForm end, rows = { ... } },
--     { key = "frost", name = "Frost", tree = 3, default = true, rows = { ... } },
--   })
-- key: saved with the player's own ticks, so keep it; name: shown on the panel and in the options;
-- tree: the talent tree (1-3, the game's own order) it is picked for; when (optional): among the
-- presets of one tree, the first whose when() is true wins, else the first without one; default:
-- used while no talent point is spent (else the first preset); rows: row ids from lib.STAT_ROWS,
-- in display order. Without presets the panel shows the five attributes and armor.
-- The spec is the tree with the most talent points (C_Traits: the three trees are trait groups of
-- one tree on Forever); the player can pick one on the "Stats" options page, and tick any row on or
-- off there. Rows ticked on top of the preset follow it, in lib.STAT_ROWS order.
-- Hit rows read "x% / cap": the caps are settings (statsHitCap 8, statsSpellHitCap 17), the value
-- turns green at the cap. Defense reads "x / 440" (lib.STAT_DEFENSE_CAP).
-- The panel hangs on the right of the character sheet and shows and hides with it. Unlocked it can
-- be dragged anywhere (it still shows only with the sheet); "Reset positions" hangs it back on.
-- Master switch: db.stats (the first row of the page, "/<cmd> stats"). While off nothing is built,
-- hooked or updated; a hook already set on the sheet stays (hooks can't be taken off) but does nothing.
-- Values are read while the panel shows, twice a second, each through pcall; a value the game
-- hides (secret) keeps the last one read, or "?".
-- Settings: stats, statsSpec ("auto" or a preset key), statsHitCap, statsSpellHitCap,
-- statsRows = { [preset key] = { [row id] = true/false } } (only what the player changed), statsPoint.
-- ns.StatsLines() -> { { id, label, value, capped } } as shown; ns.StatsPreset() -> preset, auto;
-- ns.StatsAttach() hooks the character sheet (again, when it was not there yet);
-- ns.StatsOptions(page, UI) fills the options page.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local IsSecret = lib.IsSecret
lib.STAT_DEFENSE_CAP = 440

-- one readable number from an API call, or nil (missing API, an error, a secret value)
local function Num(v)
	if IsSecret(v) or type(v) ~= "number" then return nil end
	return v
end
local function Call(name, ...)
	local f = rawget(_G, name) or _G[name]
	if f == nil then return nil end
	local ok, a, b, c = pcall(f, ...)
	if not ok then return nil end
	return Num(a), Num(b), Num(c)
end
local function Const(name) return Num(rawget(_G, name)) end

-- the second return (the effective value: with buffs and gear) where the call has one, else the
-- first; nil while either is hidden, so a base value never stands in for a hidden effective one
local function Effective(name, ...)
	local f = rawget(_G, name) or _G[name]
	if f == nil then return nil end
	local ok, base, effective = pcall(f, ...)
	if not ok or IsSecret(base) or IsSecret(effective) then return nil end
	if type(effective) == "number" then return effective end
	return type(base) == "number" and base or nil
end
local function Stat(i) return Effective("UnitStat", "player", i) end
-- One part of a total: value, hidden. A missing API is no part (nil, false); a call that fails or
-- answers with a secret value is hidden (nil, true). A total with a hidden part is not shown: half
-- a number would replace the last whole one.
local function Part(name, ...)
	local f = rawget(_G, name) or _G[name]
	if f == nil then return nil, false end
	local ok, v = pcall(f, ...)
	if not ok or IsSecret(v) then return nil, true end
	if type(v) ~= "number" then return nil, false end
	return v, false
end
-- the first returns of one call added up (base, bonus, penalty); nil when one of them is hidden
local function Total(name, count, ...)
	local f = rawget(_G, name) or _G[name]
	if f == nil then return nil end
	local r = { pcall(f, ...) }
	if not r[1] then return nil end
	local sum
	for i = 2, count + 1 do
		if IsSecret(r[i]) then return nil end
		if type(r[i]) == "number" then sum = (sum or 0) + r[i] end
	end
	if type(r[2]) ~= "number" then return nil end
	return sum
end
local function Power(api) return Total(api, 3, "player") end
-- hit: the rating's bonus plus the flat modifier (talents, auras), as the game's own sheet adds them
local function Hit(rating, modifier, fallback)
	local id = Const(rating)
	local fromRating, ratingHidden
	if id then fromRating, ratingHidden = Part("GetCombatRatingBonus", id) end
	local mod, modHidden = Part(modifier)
	if mod == nil and not modHidden and fallback then mod, modHidden = Part(fallback) end
	if ratingHidden or modHidden then return nil end
	if fromRating == nil and mod == nil then return nil end
	return (fromRating or 0) + (mod or 0)
end
-- schools: 2 holy, 3 fire, 4 nature, 5 frost, 6 shadow, 7 arcane; nil: the best of them (none
-- while one is hidden)
local function School(api, school)
	if school then return (Call(api, school)) end
	local best
	for s = 2, 7 do
		local v, hidden = Part(api, s)
		if hidden then return nil end
		if v and (not best or v > best) then best = v end
	end
	return best
end

local function Int(v) return v and ("%d"):format(math.floor(v + 0.5)) end
local function Pct(v) return v and ("%.1f%%"):format(v) end

-- a row: id, label (panel and options), read(db) -> text or nil, capped (true: green), tip (optional)
local function Attribute(id, label, index, tip)
	return { id = id, label = label, tip = tip, read = function() return Int(Stat(index)) end }
end
local function HitRow(id, label, rating, modifier, fallback, capKey, what)
	return { id = id, label = label,
		tip = "Your chance to hit with " .. what .. ", from gear and talents. 10 hit rating is 1%. The number after the slash is the cap, a setting on the Stats page.",
		read = function(db)
			local v = Hit(rating, modifier, fallback)
			if not v then return nil end
			local cap = tonumber(db[capKey]) or 0
			return ("%.1f%% / %d%%"):format(v, cap), v >= cap
		end }
end
local function SchoolRow(id, label, school)
	return { id = id, label = label, read = function() return Int(School("GetSpellBonusDamage", school)) end }
end
local CRIT_TIP = "14 crit rating is 1%. One rating counts for melee, ranged and spells."

lib.STAT_ROWS = {
	Attribute("str", "Strength", 1),
	Attribute("agi", "Agility", 2),
	Attribute("sta", "Stamina", 3),
	Attribute("int", "Intellect", 4),
	Attribute("spi", "Spirit", 5),
	{ id = "ap", label = "Attack power", read = function() return Int(Power("UnitAttackPower")) end },
	{ id = "rap", label = "Ranged attack power", read = function() return Int(Power("UnitRangedAttackPower")) end },
	HitRow("hit", "Hit", "CR_HIT_MELEE", "GetHitModifier", nil, "statsHitCap", "melee attacks"),
	HitRow("rhit", "Ranged hit", "CR_HIT_RANGED", "GetRangedHitModifier", "GetHitModifier", "statsHitCap", "ranged attacks"),
	HitRow("spellhit", "Spell hit", "CR_HIT_SPELL", "GetSpellHitModifier", nil, "statsSpellHitCap", "spells"),
	{ id = "crit", label = "Crit", tip = CRIT_TIP, read = function() return Pct((Call("GetCritChance"))) end },
	{ id = "rcrit", label = "Ranged crit", tip = CRIT_TIP, read = function() return Pct((Call("GetRangedCritChance"))) end },
	{ id = "scrit", label = "Spell crit", tip = CRIT_TIP, read = function() return Pct(School("GetSpellCritChance")) end },
	{ id = "expertise", label = "Expertise", read = function()
		local skill, pct = Call("GetExpertise"), Call("GetExpertisePercent")
		if skill and pct then return ("%d (%.1f%%)"):format(skill, pct) end
		return Int(skill) or Pct(pct)
	end },
	{ id = "sp", label = "Spell power", tip = "The highest of your schools.",
		read = function() return Int(School("GetSpellBonusDamage")) end },
	SchoolRow("spHoly", "Holy spell power", 2),
	SchoolRow("spFire", "Fire spell power", 3),
	SchoolRow("spNature", "Nature spell power", 4),
	SchoolRow("spFrost", "Frost spell power", 5),
	SchoolRow("spShadow", "Shadow spell power", 6),
	SchoolRow("spArcane", "Arcane spell power", 7),
	{ id = "heal", label = "Healing", read = function() return Int((Call("GetSpellBonusHealing"))) end },
	{ id = "mp5", label = "Mana per 5 s, casting", tip = "The mana you get back every five seconds while you keep casting.",
		read = function()
			local _, casting = Call("GetManaRegen")
			return casting and Int(casting * 5)
		end },
	{ id = "pierce", label = "Spell Piercing", read = function() return Int((Call("GetSpellPenetration"))) end },
	{ id = "armor", label = "Armor", read = function() return Int(Effective("UnitArmor", "player")) end },
	{ id = "def", label = "Defense", read = function()
		local v = Total("UnitDefenseSkill", 2, "player")
		if not v then return nil end
		return ("%d / %d"):format(v, lib.STAT_DEFENSE_CAP), v >= lib.STAT_DEFENSE_CAP
	end },
	{ id = "dodge", label = "Dodge", read = function() return Pct((Call("GetDodgeChance"))) end },
	{ id = "parry", label = "Parry", read = function() return Pct((Call("GetParryChance"))) end },
	{ id = "block", label = "Block", read = function() return Pct((Call("GetBlockChance"))) end },
}
local ROW = {}
for _, r in ipairs(lib.STAT_ROWS) do ROW[r.id] = r end

local GENERIC = { key = "all", rows = { "sta", "str", "agi", "int", "spi", "armor" } }
local DEFAULT_POINT = { "TOPLEFT", "UIParent", "TOPLEFT", 400, -120 } -- about where the sheet ends
local W, PAD, TOP, STEP = 206, 8, 24, 16
local GREEN = { 0.45, 0.95, 0.45 }

-- points spent per talent tree, in the game's order: { n, n, n }, or nil when it can't be read
local function TreePoints()
	local CT, TR = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
	if not (CT and TR and CT.GetActiveConfigID and TR.GetConfigInfo and TR.GetGroupDisplayInfoByTreeID
		and TR.GetGroupCurrencyInfo) then return nil end
	local ok, points = pcall(function()
		local configID = CT.GetActiveConfigID()
		if IsSecret(configID) or not configID then return nil end
		local config = TR.GetConfigInfo(configID)
		local treeID = config and config.treeIDs and config.treeIDs[1]
		if not treeID then return nil end
		local groups = {}
		for _, g in ipairs(TR.GetGroupDisplayInfoByTreeID(treeID) or {}) do groups[#groups + 1] = g end
		table.sort(groups, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
		local ids = {}
		for i, g in ipairs(groups) do ids[i] = g.groupID end
		local spent = {}
		for _, g in ipairs(TR.GetGroupCurrencyInfo(configID, ids) or {}) do
			local c = g.currencyInfos and g.currencyInfos[1]
			if c and Num(c.spent) then spent[g.traitNodeGroupID] = c.spent end
		end
		local out = {}
		for i, g in ipairs(groups) do out[i] = spent[g.groupID] or 0 end
		return out
	end)
	return ok and points or nil
end
lib.StatTreePoints = TreePoints

function lib.InstallStats(ns)
	local d = ns.defaults
	for k, v in pairs({ stats = true, statsSpec = "auto", statsHitCap = 8, statsSpellHitCap = 17 }) do
		if d[k] == nil then d[k] = v end
	end
	d.statsRows = d.statsRows or {}
	d.statsPoint = d.statsPoint or lib.Copy(DEFAULT_POINT)
	ns.statPresets = ns.statPresets or {}
	function ns.StatPresets(list) ns.statPresets = list or {} end

	local M = {}
	ns.modules[#ns.modules + 1] = M
	local frame, sheet, watcher
	local lines, last, lastCapped = {}, {}, {}

	-- the preset by talents: the tree with the most points (the first on a tie)
	local function Guess()
		local presets = ns.statPresets
		if #presets == 0 then return GENERIC end
		local lead, best = nil, 0
		for i, n in ipairs(TreePoints() or {}) do
			if n > best then lead, best = i, n end
		end
		if lead then
			local plain
			for _, p in ipairs(presets) do
				if p.tree == lead then
					if p.when then
						local ok, on = pcall(p.when)
						if ok and on then return p end
					else
						plain = plain or p
					end
				end
			end
			if plain then return plain end
		end
		for _, p in ipairs(presets) do if p.default then return p end end
		return presets[1]
	end
	-- the preset in use, and whether it was guessed (false: the player picked it)
	function ns.StatsPreset()
		local want = ns.db and ns.db.statsSpec
		if want and want ~= "auto" then
			for _, p in ipairs(ns.statPresets) do if p.key == want then return p, false end end
		end
		return Guess(), true
	end

	local function RowOn(preset, id)
		local own = ns.db.statsRows and ns.db.statsRows[preset.key]
		if own and own[id] ~= nil then return own[id] and true or false end
		for _, r in ipairs(preset.rows) do if r == id then return true end end
		return false
	end
	-- the rows to show: the preset's in its order, then the ones ticked on top of it
	local function Rows(preset)
		local out, seen = {}, {}
		for _, id in ipairs(preset.rows) do
			if ROW[id] and not seen[id] then
				seen[id] = true
				if RowOn(preset, id) then out[#out + 1] = ROW[id] end
			end
		end
		for _, r in ipairs(lib.STAT_ROWS) do
			if not seen[r.id] and RowOn(preset, r.id) then out[#out + 1] = r end
		end
		return out
	end

	function ns.StatsLines()
		local out = {}
		if not ns.db then return out end
		for _, r in ipairs(Rows((ns.StatsPreset()))) do
			local ok, text, capped = pcall(r.read, ns.db)
			if ok and text then
				last[r.id], lastCapped[r.id] = text, capped and true or false
			else -- hidden: the last one read, with its colour
				text, capped = last[r.id] or "?", lastCapped[r.id]
			end
			out[#out + 1] = { id = r.id, label = r.label, value = text, capped = capped and true or false, tip = r.tip }
		end
		return out
	end

	local function Docked()
		local p = ns.db.statsPoint
		return p[1] == DEFAULT_POINT[1] and p[3] == DEFAULT_POINT[3] and p[4] == DEFAULT_POINT[4] and p[5] == DEFAULT_POINT[5]
	end

	local function Paint()
		local UI = ns.UI
		local preset = ns.StatsPreset()
		frame.spec:SetText(preset.name or "")
		local shown = ns.StatsLines()
		for i, l in ipairs(shown) do
			local line = lines[i]
			if not line then
				line = CreateFrame("Frame", nil, frame)
				line:SetHeight(STEP)
				line:SetPoint("TOPLEFT", PAD, -TOP - (i - 1) * STEP)
				line:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
				line.label = UI.Font(line, 12, UI.C.dim); line.label:SetPoint("LEFT")
				line.value = UI.Font(line, 12, UI.C.text); line.value:SetPoint("RIGHT"); line.value:SetJustifyH("RIGHT")
				-- hover only: clicks fall through to the panel, so it can be dragged by a row
				if line.SetMouseMotionEnabled and line.SetMouseClickEnabled then
					line:SetMouseMotionEnabled(true); line:SetMouseClickEnabled(false)
					line:SetScript("OnEnter", function(self)
						if not (self.tip and ns.db.explain) then return end
						GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
						GameTooltip:SetText(self.title)
						GameTooltip:AddLine(self.tip, 1, 1, 1, true)
						GameTooltip:Show()
					end)
					line:SetScript("OnLeave", function() GameTooltip:Hide() end)
				end
				lines[i] = line
			end
			line.title, line.tip = l.label, l.tip
			line.label:SetText(l.label)
			line.value:SetText(l.value)
			line.value:SetTextColor(unpack(l.capped and GREEN or UI.C.text))
			line:Show()
		end
		for i = #shown + 1, #lines do lines[i]:Hide() end
		frame.none:SetShown(#shown == 0)
		frame:SetHeight(TOP + (#shown > 0 and #shown * STEP or 30) + PAD)
	end

	local function Place()
		local scale = ns.db.scales and ns.db.scales.statsPoint or 1
		if sheet and sheet:IsShown() and Docked() then
			if frame:GetScale() ~= scale then frame:SetScale(scale) end
			frame:ClearAllPoints()
			frame:SetPoint("TOPLEFT", sheet, "TOPRIGHT", 2, -16)
		else
			ns.ApplyPoint(frame, "statsPoint")
		end
	end

	local function Build()
		if frame or not ns.UI then return frame end
		local UI = ns.UI
		frame = CreateFrame("Frame", ns.addonName .. "Stats", UIParent, "BackdropTemplate")
		frame:SetSize(W, TOP + PAD)
		frame:Hide()
		UI.Box(frame)
		frame.title = UI.FrameTitle(frame, true); frame.title:SetText("Stats")
		frame.spec = UI.Font(frame, 12, UI.C.dim)
		frame.spec:SetPoint("TOPRIGHT", -PAD, -7); frame.spec:SetJustifyH("RIGHT")
		frame.none = UI.Font(frame, 12, UI.C.dim)
		frame.none:SetPoint("TOPLEFT", PAD, -TOP); frame.none:SetWidth(W - PAD * 2)
		frame.none:SetText("Every row is off. Tick some on the Stats page of the options.")
		frame.none:Hide()
		ns.MakeMovable(frame, "statsPoint", true)
		frame:EnableMouse(ns.unlocked and true or false)
		-- the wheel resizes it (Core.lua) and saves where it sits: hanging on the sheet, it keeps hanging
		local wheel = frame:GetScript("OnMouseWheel")
		if wheel then
			frame:SetScript("OnMouseWheel", function(self, delta)
				local was = Docked()
				wheel(self, delta)
				if was then ns.db.statsPoint = lib.Copy(DEFAULT_POINT); Place() end
			end)
		end
		local since = 0
		frame:SetScript("OnUpdate", function(_, elapsed) -- runs only while the panel shows
			since = since + (elapsed or 0)
			if since < 0.5 then return end
			since = 0
			Paint()
		end)
		return frame
	end

	local function Sync()
		if not ns.db then return end
		if not ns.db.stats then
			if frame then frame:Hide() end
			if watcher then watcher:UnregisterAllEvents() end
			return
		end
		if not Build() then return end
		ns.StatsAttach()
		local show = ns.unlocked or (sheet and sheet:IsShown())
		if not show then frame:Hide() return end
		local ok, strata = pcall(function() return sheet and sheet:IsShown() and sheet:GetFrameStrata() end)
		if ok and type(strata) == "string" then frame:SetFrameStrata(strata) end
		Place()
		Paint()
		frame:Show()
	end

	-- hook the character sheet once; when it isn't there yet, look again as addons load
	function ns.StatsAttach()
		local cf = rawget(_G, "CharacterFrame")
		if type(cf) == "table" and cf.HookScript and cf.IsShown then
			if cf ~= sheet then
				sheet = cf
				cf:HookScript("OnShow", Sync)
				cf:HookScript("OnHide", Sync)
			end
			if watcher then watcher:UnregisterAllEvents() end
			return true
		end
		if not watcher then
			watcher = CreateFrame("Frame")
			watcher:SetScript("OnEvent", function() if ns.StatsAttach() then Sync() end end)
		end
		watcher:RegisterEvent("ADDON_LOADED")
		return false
	end

	function M:Init() Sync() end
	function M:Update() Sync() end

	-- the options page: the master switch, the spec, the caps, then a switch per row
	function ns.StatsOptions(p, UI)
		local CW = UI.CONTENT_W
		local on = function() return ns.db.stats end
		p:Add(select(2, UI.DBToggle(p, 0, p.y, CW, "stats", "Show the stats panel beside the character sheet")) + 4)
		local function Cap(label, key, values)
			local texts = {}
			for i, v in ipairs(values) do texts[i] = v .. "%" end
			p:Add(select(2, UI.Cycle(p, p.y, label, texts,
				function() return tostring(ns.db[key]) .. "%" end,
				function(v) ns.db[key] = tonumber((v:gsub("%%", ""))) end)))
		end
		Cap("Hit cap, melee and ranged", "statsHitCap", { 8, 9 })
		Cap("Hit cap, spells", "statsSpellHitCap", { 16, 17 })
		-- the spec last, as the heading of its rows (a section title would not fit the page)
		-- the preset the page shows, fixed at each sync: a switch then writes to the spec whose ticks
		-- it shows, also when the spec in use changed since (Bear Form with the page open)
		local shown, shownAuto
		UI.Syncer(function() shown, shownAuto = ns.StatsPreset() end)
		local function Shown()
			if not shown then shown, shownAuto = ns.StatsPreset() end
			return shown, shownAuto
		end
		-- another spec than the page shows (talents, Bear Form), with or without the character sheet
		-- open: the page follows. Only while the page shows and the panel is on.
		local since = 0
		p:SetScript("OnUpdate", function(_, elapsed)
			since = since + (elapsed or 0)
			if since < 0.5 then return end
			since = 0
			if not ns.db.stats or not shown then return end
			local win = ns.optionsState and ns.optionsState.win
			if ns.StatsPreset() ~= shown and win and win.Sync then win.Sync() end
		end)
		local presets = ns.statPresets
		if #presets > 1 then
			local names, keyOf = { "Auto" }, {}
			for _, pr in ipairs(presets) do names[#names + 1] = pr.name; keyOf[pr.name] = pr.key end
			p:Add(select(2, UI.Cycle(p, p.y, "Spec, and its rows", names,
				function()
					local pr, auto = Shown()
					return auto and "Auto" or pr.name
				end,
				function(v) ns.db.statsSpec = keyOf[v] or "auto" end,
				function()
					local pr, auto = Shown()
					return auto and ((pr.name or "") .. ", by talent points") or "Picked by hand"
				end)))
		end
		p:Add(4)
		local third = math.floor(CW / 3)
		local n = #lib.STAT_ROWS
		local perCol = math.ceil(n / 3)
		for i, r in ipairs(lib.STAT_ROWS) do
			local col, row = math.floor((i - 1) / perCol), (i - 1) % perCol
			UI.Toggle(p, col * third, p.y - row * 26, third - 6, r.label, nil,
				function() return RowOn((Shown()), r.id) end,
				function(v)
					local key = Shown().key
					ns.db.statsRows = ns.db.statsRows or {}
					ns.db.statsRows[key] = ns.db.statsRows[key] or {}
					ns.db.statsRows[key][r.id] = v and true or false
				end):SetDepends(on)
		end
		p:Add(perCol * 26)
	end
end
