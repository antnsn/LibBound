-- tests/stats.lua: the stats panel (Stats.lua, LibBound 94) for wowbench scenarios. The stand-in
-- client has no character sheet and no stat API: this fakes both, and holds the checks every Bound
-- addon runs on its presets. Synced into Libs/LibBound/tests/ by tools/sync-libbound.sh.
--   local S = dofile(wb.dir .. "/Libs/LibBound/tests/stats.lua")
--   S.Fake(values)        after wb.login(): the stat API (S.v holds the numbers) and CharacterFrame
--   S.Trees({ 0, 31, 20 }) talent points per tree; S.Open() / S.Close() the character sheet
--   S.Ids(ns) -> row ids as shown; S.Value(ns, id) -> its text, capped
--   S.Click(ns, label)    the switch with that label on the Stats options page
--   S.Run(ns, cases)      every shared check; cases = { { trees = {..}, name = "Fire",
--                         rows = { "spellhit", ... }, before = function() end }, ... }
--   S.Off(ns)             the checks for a login with the panel turned off (saved stats = false)
local S = {}
local wb = _G.wb
local L = dofile(wb.dir .. "/Libs/LibBound/tests/layout.lua")
S.L = L

S.v = {
	stat = { 120, 80, 150, 60, 40 }, ap = { 300, 20, 0 }, rap = { 250, 10, 0 },
	rating = { [6] = 3, [7] = 3.5, [8] = 4 }, hitMod = 2, rangedHitMod = 2, spellHitMod = 3,
	crit = 12.34, rcrit = 11.5, scrit = { 0, 5, 6, 7, 8, 9, 10 }, sp = { 0, 50, 210, 60, 180, 190, 170 },
	heal = 333, regen = { 6, 2.4 }, pierce = 15, armor = { 1000, 1234 }, defense = { 300, 12 },
	dodge = 5.5, parry = 6.5, block = 7.5, expertise = 8, expertisePct = 2, trees = nil,
}

function S.Fake(values)
	local G, v = wb.G, S.v
	for k, x in pairs(values or {}) do v[k] = x end
	local function set(name, fn) rawset(G, name, fn) end
	rawset(G, "CR_HIT_MELEE", 6); rawset(G, "CR_HIT_RANGED", 7); rawset(G, "CR_HIT_SPELL", 8)
	set("UnitStat", function(_, i) return v.stat[i], v.stat[i], 0, 0 end)
	set("UnitAttackPower", function() return unpack(v.ap) end)
	set("UnitRangedAttackPower", function() return unpack(v.rap) end)
	set("GetCombatRatingBonus", function(id) return v.rating[id] end)
	set("GetHitModifier", function() return v.hitMod end)
	set("GetRangedHitModifier", function() return v.rangedHitMod end)
	set("GetSpellHitModifier", function() return v.spellHitMod end)
	set("GetCritChance", function() return v.crit end)
	set("GetRangedCritChance", function() return v.rcrit end)
	set("GetSpellCritChance", function(s) return v.scrit[s] end)
	set("GetSpellBonusDamage", function(s) return v.sp[s] end)
	set("GetSpellBonusHealing", function() return v.heal end)
	set("GetManaRegen", function() return unpack(v.regen) end)
	set("GetSpellPenetration", function() return v.pierce end)
	set("UnitArmor", function() return unpack(v.armor) end)
	set("UnitDefenseSkill", function() return unpack(v.defense) end)
	set("GetDodgeChance", function() return v.dodge end)
	set("GetParryChance", function() return v.parry end)
	set("GetBlockChance", function() return v.block end)
	set("GetExpertise", function() return v.expertise end)
	set("GetExpertisePercent", function() return v.expertisePct end)
	-- the three trees as trait groups of one tree, listed out of order on purpose
	rawset(G, "C_ClassTalents", { GetActiveConfigID = function() return 7 end })
	rawset(G, "C_Traits", {
		GetConfigInfo = function() return { treeIDs = { 70 } } end,
		GetGroupDisplayInfoByTreeID = function()
			return { { groupID = 103, orderIndex = 3 }, { groupID = 101, orderIndex = 1 }, { groupID = 102, orderIndex = 2 } }
		end,
		GetGroupCurrencyInfo = function(_, ids)
			local out = {}
			for _, id in ipairs(ids) do
				out[#out + 1] = { traitNodeGroupID = id, currencyInfos = { { spent = (v.trees or {})[id - 100] or 0 } } }
			end
			return out
		end,
	})
	local sheet = G.CreateFrame("Frame", "CharacterFrame", G.UIParent)
	sheet:SetSize(384, 512); sheet:SetPoint("TOPLEFT", 16, -116); sheet:Hide()
	rawset(G, "CharacterFrame", sheet)
	S.sheet = sheet
	if wb.ns.StatsAttach and wb.ns.db and wb.ns.db.stats then wb.ns.StatsAttach() end
	return sheet
end
function S.Trees(points) S.v.trees = points end
function S.Open() S.sheet:Hide(); S.sheet:Show(); wb.advance(0.6) end
function S.Close() S.sheet:Hide(); wb.advance(0.1) end
function S.Panel(ns) return wb.frame(ns.addonName .. "Stats") end

function S.Ids(ns)
	local out = {}
	for _, l in ipairs(ns.StatsLines()) do out[#out + 1] = l.id end
	return out
end
function S.Value(ns, id)
	for _, l in ipairs(ns.StatsLines()) do if l.id == id then return l.value, l.capped end end
end
-- what the panel draws: "label=value" per shown line
function S.Drawn(ns)
	local out = {}
	local p = S.Panel(ns)
	for _, c in ipairs(p and p.__children or {}) do
		if c.__shown ~= false and c.label and c.value then out[#out + 1] = (c.label.__text or "") .. "=" .. (c.value.__text or "") end
	end
	return out
end

local function StatsPage(ns)
	local opt = ns.optionsState
	if not (opt and opt.win and opt.win:IsShown()) then ns.ToggleOptions() end
	for i, pg in ipairs(opt.pages) do if pg.title == "Stats" then opt.Select(i); return pg.frame end end
end
function S.Click(ns, label)
	-- a switch row (its first text is the label) or a segment of a choice, anywhere on the page
	local function Find(f)
		for _, c in ipairs(f.__children or {}) do
			if c.__kind == "Button" and c.__shown ~= false then
				for _, r in ipairs(c.__regions or {}) do
					if r.__kind == "FontString" then
						if r.__text == label then return c end
						break
					end
				end
			end
			local hit = Find(c)
			if hit then return hit end
		end
	end
	local b = Find(StatsPage(ns))
	if b then b:Click(); wb.advance(0.6); return true end
	wb.check(false, ("the Stats page has a switch %q"):format(label))
end

local function PanelFits(ns, what)
	local p = S.Panel(ns)
	local probs = L.Problems(p)
	wb.check(#probs == 0, ("the panel fits (%s)%s"):format(what, #probs > 0 and (": " .. table.concat(probs, "; ")) or ""))
end

local MASTER = "Show the stats panel beside the character sheet"

function S.Run(ns, cases)
	local labelOf = {}
	for _, r in ipairs(ns.lib.STAT_ROWS) do labelOf[r.id] = r.label end
	wb.check(S.Panel(ns) == nil or not S.Panel(ns):IsShown(), "no panel while the character sheet is closed")
	-- 1. every spec: its rows, in order, and never an empty panel
	for _, c in ipairs(cases) do
		S.Trees(c.trees)
		if c.before then c.before() end
		S.Open()
		local what = c.name or "no spec"
		wb.check(wb.shown(ns.addonName .. "Stats"), what .. ": the panel shows with the character sheet")
		wb.expect(what .. ": rows", table.concat(S.Ids(ns), " "), table.concat(c.rows, " "))
		wb.expect(what .. ": lines drawn", #S.Drawn(ns), #c.rows)
		wb.check(#S.Drawn(ns) > 0, what .. ": never empty")
		wb.expect(what .. ": the spec's name on the panel", S.Panel(ns).spec.__text or "", c.name or "")
		for _, l in ipairs(ns.StatsLines()) do
			wb.check(l.value ~= "?" and l.value ~= "", what .. ": " .. l.id .. " has a value (" .. tostring(l.value) .. ")")
		end
		PanelFits(ns, what)
		if c.after then c.after() end
		S.Close()
		wb.check(not wb.shown(ns.addonName .. "Stats"), what .. ": it hides with the character sheet")
	end
	local c = cases[1]
	S.Trees(c.trees); if c.before then c.before() end
	S.Open()
	local p = S.Panel(ns)
	-- it hangs on the sheet's right edge
	local pt = p.__points[1]
	wb.check(pt and pt[1] == "TOPLEFT" and pt[2] == S.sheet and pt[3] == "TOPRIGHT", "the panel hangs on the right of the character sheet")
	-- 2. rows are switched on the options page: one off, three hit rows on
	local first = c.rows[1]
	S.Click(ns, labelOf[first])
	wb.check(S.Value(ns, first) == nil, "a row ticked off is gone (" .. first .. ")")
	S.Click(ns, labelOf[first])
	wb.expect("ticked on again, in its place", S.Ids(ns)[1], first)
	for _, id in ipairs({ "hit", "rhit", "spellhit" }) do
		if S.Value(ns, id) == nil then S.Click(ns, labelOf[id]) end
		wb.check(S.Value(ns, id) ~= nil, "a row ticked on shows (" .. id .. ")")
	end
	PanelFits(ns, "with the three hit rows")
	-- 3. hit reads "x% / cap", green at the cap; the caps are settings
	wb.expect("hit: rating plus modifier, with the cap", S.Value(ns, "hit"), "5.0% / 8%")
	wb.expect("ranged hit", S.Value(ns, "rhit"), "5.5% / 8%")
	wb.expect("spell hit", S.Value(ns, "spellhit"), "7.0% / 17%")
	wb.check(select(2, S.Value(ns, "hit")) == false, "below the cap: not marked")
	S.Click(ns, "9%")
	wb.expect("the melee and ranged cap is a setting", S.Value(ns, "hit"), "5.0% / 9%")
	S.Click(ns, "16%")
	wb.expect("the spell cap is a setting", S.Value(ns, "spellhit"), "7.0% / 16%")
	S.v.hitMod = 6
	wb.advance(0.6)
	local text, capped = S.Value(ns, "hit")
	wb.expect("hit at the cap", text, "9.0% / 9%")
	wb.check(capped == true, "at the cap: marked")
	local drawn = table.concat(S.Drawn(ns), "; ")
	wb.check(drawn:find("Hit=9.0% / 9%", 1, true), "the panel draws it (" .. drawn .. ")")
	-- hidden while at the cap: the last number keeps its mark
	rawset(wb.G, "GetHitModifier", function() return wb.SECRET end)
	wb.advance(0.6)
	text, capped = S.Value(ns, "hit")
	wb.check(text == "9.0% / 9%" and capped == true, "hidden at the cap: still marked")
	rawset(wb.G, "GetHitModifier", function() return S.v.hitMod end)
	S.v.hitMod = 2
	S.Click(ns, "8%"); S.Click(ns, "17%")
	-- 4. a value the game hides keeps the last one read
	local before = S.Value(ns, "hit")
	rawset(wb.G, "GetHitModifier", function() return wb.SECRET end)
	rawset(wb.G, "GetCombatRatingBonus", function() return wb.SECRET end)
	wb.advance(0.6)
	wb.expect("a hidden value keeps the last one read", S.Value(ns, "hit"), before)
	rawset(wb.G, "GetHitModifier", function() return S.v.hitMod end)
	wb.advance(0.6)
	wb.expect("half hidden (the rating only): still the last whole number, not the modifier alone", S.Value(ns, "hit"), before)
	rawset(wb.G, "GetCombatRatingBonus", function(id) return S.v.rating[id] end)
	rawset(wb.G, "UnitAttackPower", function() return 300, wb.SECRET, 0 end)
	S.Click(ns, labelOf.ap); if S.Value(ns, "ap") == nil then S.Click(ns, labelOf.ap) end
	wb.check(S.Value(ns, "ap") ~= "300", "attack power with a hidden bonus is not shown as the base alone (" .. tostring(S.Value(ns, "ap")) .. ")")
	rawset(wb.G, "UnitAttackPower", function() return unpack(S.v.ap) end)
	wb.advance(0.6)
	wb.expect("readable again", S.Value(ns, "ap"), "320")
	-- the spec changes with the Stats page open: the switches follow, and write to the spec they show
	-- (with the character sheet closed too: the page looks for itself)
	-- a base of 1 with the effective value hidden: the last whole number (or "?"), never the base
	rawset(wb.G, "UnitStat", function() return 1, wb.SECRET, 0, 0 end)
	rawset(wb.G, "UnitArmor", function() return 1, wb.SECRET end)
	for _, id in ipairs({ "sta", "armor" }) do
		if S.Value(ns, id) == nil then S.Click(ns, labelOf[id]) end
		wb.advance(0.6)
		local got = S.Value(ns, id)
		wb.check(got == "?" or got == (id == "sta" and "150" or "1234"),
			"a hidden effective value is not replaced by the base (" .. id .. ": " .. tostring(got) .. ")")
	end
	rawset(wb.G, "UnitStat", function(_, i) return S.v.stat[i], S.v.stat[i], 0, 0 end)
	rawset(wb.G, "UnitArmor", function() return unpack(S.v.armor) end)
	local far = cases[#cases]
	if far.name ~= c.name and not far.before then
		S.Close()
		S.Trees(far.trees)
		wb.advance(0.6)
		local now = ns.StatsPreset()
		wb.expect("the spec changed with the page open", now.name, far.name)
		S.Click(ns, labelOf[far.rows[1]])
		wb.check(ns.db.statsRows[now.key] and ns.db.statsRows[now.key][far.rows[1]] == false,
			"a switch writes to the spec the page shows now (" .. now.key .. ")")
		S.Trees(c.trees)
		S.Open()
	end
	-- 5. every row off: a line that says so, not an empty box
	for _, id in ipairs(S.Ids(ns)) do S.Click(ns, labelOf[id]) end
	wb.expect("every row off: no lines", #S.Drawn(ns), 0)
	wb.check(p.none.__shown ~= false and (p.none.__text or "") ~= "", "every row off: the panel says so")
	PanelFits(ns, "every row off")
	ns.db.statsRows = {}
	wb.advance(0.6)
	wb.expect("the preset's rows are back", table.concat(S.Ids(ns), " "), table.concat(c.rows, " "))
	-- 6. the spec can be picked by hand
	if #ns.statPresets > 1 then
		local other = ns.statPresets[#ns.statPresets]
		ns.db.statsSpec = other.key
		wb.advance(0.6)
		wb.expect("a spec picked by hand", p.spec.__text, other.name)
		wb.expect("its rows", table.concat(S.Ids(ns), " "), table.concat(other.rows, " "))
		ns.db.statsSpec = "auto"
		wb.advance(0.6)
	end
	-- 7. the master switch
	S.Click(ns, MASTER)
	wb.check(ns.db.stats == false, "the master switch turns the panel off")
	wb.check(not wb.shown(ns.addonName .. "Stats"), "off: the panel is gone")
	S.Open()
	wb.check(not wb.shown(ns.addonName .. "Stats"), "off: opening the character sheet shows nothing")
	S.Click(ns, MASTER)
	wb.check(wb.shown(ns.addonName .. "Stats"), "on again: the panel is back")
	-- 8. unlocked it shows without the sheet, can be dragged off it, and Reset hangs it back on
	ns.optionsState.win:Hide()
	S.Close()
	wb.slash(ns.cfg.slash[1] .. " unlock")
	wb.check(wb.shown(ns.addonName .. "Stats"), "unlocked: the panel shows to be placed")
	PanelFits(ns, "unlocked")
	ns.db.statsPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", 700, 500 } -- as a drag saves it
	wb.slash(ns.cfg.slash[1] .. " lock")
	wb.check(not wb.shown(ns.addonName .. "Stats"), "locked: hidden with the sheet closed")
	S.Open()
	wb.check(p.__points[1][2] ~= S.sheet, "dragged away, it no longer hangs on the sheet")
	wb.slash(ns.cfg.slash[1] .. " reset")
	wb.check(p.__points[1][2] == S.sheet, "Reset positions hangs it back on")
	S.Close()
end

-- a login with the panel off: nothing built, nothing hooked
function S.Off(ns)
	S.Fake()
	S.Open()
	wb.check(S.Panel(ns) == nil, "off from the start: no panel is built")
	wb.check(next(S.sheet.__scripts or {}) == nil, "off: nothing is hooked on the character sheet")
	wb.slash(ns.cfg.slash[1] .. " stats")
	wb.check(wb.shown(ns.addonName .. "Stats"), "/stats turns it on, the panel shows")
	wb.slash(ns.cfg.slash[1] .. " stats")
	wb.check(not wb.shown(ns.addonName .. "Stats"), "/stats turns it off again")
end

return S
