-- LibBound Camp Benefits: Forever's campfire buff (spell 1229741). Sitting or crafting by a campfire
-- for a minute gives one aura whose tooltip lists the bonus of each camp feature around the fire
-- (Camp Chair, First Aid Kit, ...). The timer itself is a buff timer (BuffTimer.lua, key "camp");
-- this file adds the feature check: when a new Camp Benefits shows up (out of combat), chat names
-- the features you ticked that it doesn't have. Every Bound addon gets it (Bound:NewAddon); an addon
-- turns it off with { camp = false }. The settings page "Camp" follows Extras; an addon that wants
-- the section on a page of its own sets { campPage = false } and calls ns.CampOptions(page, UI).
-- Settings: the camp* timer keys, campMissing (say what's missing), campWhen (Reminders.lua: both wait), campWant = { [feature] = true }.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

lib.CAMP_SPELL = 1229741

-- one entry per bonus: the basic feature and the upgrades that replace it (same bonus). id: the
-- recipe spell, whose name is the feature's name in the client's language (English as fallback).
-- what: short, it shares a half-width switch label with the name (93)
lib.CAMP_FEATURES = {
	{ key = "tent", label = "Camp Tent", what = "rested XP", names = { { 1229432, "Camp Tent" }, { 1263031, "Tanning Rack" }, { 1263079, "Sewing Machine" } } },
	{ key = "chair", label = "Camp Chair", what = "crit", names = { { 1229517, "Camp Chair" }, { 1262985, "Field Guide" }, { 1262982, "Trapper's Workbench" } } },
	{ key = "firstAid", label = "First Aid Kit", what = "Stamina", names = { { 1307244, "First Aid Kit" }, { 1262996, "Toxin Study" }, { 1263001, "Plague Doctor's Laboratory" } } },
	{ key = "fish", label = "Fish Bowl", what = "all stats %", names = { { 1229745, "Fish Bowl" }, { 1262990, "Fishing Rack" }, { 1262998, "Fishing Hut" } } },
	{ key = "incense", label = "Incense Candle", what = "Intellect", names = { { 1229705, "Incense Candle" }, { 1262980, "Greenhouse" }, { 1263070, "Seed Hybridizer" } } },
	{ key = "mana", label = "Mana Well", what = "mana per 5 s", names = { { 1230564, "Mana Well" }, { 1263005, "Fermenter" }, { 1263078, "Alchemy Laboratory" } } },
	{ key = "sharpening", label = "Sharpening Wheel", what = "Strength", names = { { 1230171, "Sharpening Wheel" }, { 1263041, "Anvil" }, { 1263073, "Master Forge" } } },
	{ key = "lodestone", label = "Lodestone", what = "attack power", names = { { 1230161, "Lodestone" }, { 1262975, "Rock Garden" }, { 1263071, "Molten Foundry" } } },
	{ key = "lute", label = "Enchanted Lute", what = "armor, stats, resists", names = { { 1230643, "Enchanted Lute" }, { 1263056, "Arcane Salvager" }, { 1263082, "Arcane Forge" } } },
	{ key = "banner", label = "Faction Banner", what = "Spirit", names = { { 1229504, "Faction Banner" }, { 1263425, "Faction Banner" }, { 1263032, "Spinning Wheel" }, { 1263080, "Loom" } } },
}

-- ticked by default, per class: what that class gains from (the rest can be ticked by hand)
local COMMON = { tent = true, firstAid = true, fish = true, chair = true }
local BY_CLASS = {
	WARRIOR = { sharpening = true, lodestone = true }, ROGUE = { lodestone = true },
	HUNTER = { mana = true }, PALADIN = { mana = true, incense = true },
	SHAMAN = { mana = true, incense = true }, DRUID = { mana = true, incense = true },
	MAGE = { mana = true, incense = true }, WARLOCK = { mana = true, incense = true },
	PRIEST = { mana = true, incense = true, banner = true },
}

function lib.InstallCamp(ns)
	local d = ns.defaults
	d.campMissing = d.campMissing ~= false
	if d.campWant == nil then
		local want = {}
		for k in pairs(COMMON) do want[k] = true end
		for k in pairs(BY_CLASS[ns.cfg.class] or {}) do want[k] = true end
		d.campWant = want
	end

	local isSecret = ns.IsSecret
	local lastKey -- the Camp Benefits instance (id and expiry) last checked

	local function Names(f) -- the feature's names, localized where the client knows the recipe
		local out = {}
		for _, n in ipairs(f.names) do
			local ok, name = pcall(C_Spell.GetSpellName, n[1])
			out[#out + 1] = n[2]
			if ok and type(name) == "string" and not isSecret(name) and name ~= n[2] then out[#out + 1] = name end
		end
		return out
	end

	-- the features the current Camp Benefits has, as { [key] = true }; nil when there is none or
	-- it can't be read (combat, secret values), plus the instance key
	function ns.CampFeatures()
		local ok, aura = pcall(C_UnitAuras.GetUnitAuraBySpellID, "player", lib.CAMP_SPELL)
		if not ok or not aura or isSecret(aura) then return nil end
		local id, exp = aura.auraInstanceID, aura.expirationTime
		if isSecret(id) or isSecret(exp) or not id then return nil end
		local ok2, tip = pcall(C_TooltipInfo.GetUnitAuraByAuraInstanceID, "player", id)
		if not ok2 or not tip or isSecret(tip) or isSecret(tip.lines) or not tip.lines then return nil end
		local text = {}
		for _, line in ipairs(tip.lines) do
			local t = line.leftText
			if isSecret(t) then return nil end
			if type(t) == "string" then
				for entry in t:gmatch("[^\r\n]+") do text[#text + 1] = entry end
			end
		end
		local have = {}
		for _, f in ipairs(lib.CAMP_FEATURES) do
			for _, name in ipairs(Names(f)) do
				for _, entry in ipairs(text) do
					local s = entry:find(name, 1, true)
					if s and entry:sub(1, s - 1):match("^%s*$") then have[f.key] = true end
				end
			end
		end
		return have, id .. ":" .. exp
	end

	-- the ticked features this Camp Benefits lacks (labels), or nil when there's nothing to read
	function ns.CampMissing()
		local have, key = ns.CampFeatures()
		if not have then return nil end
		local missing = {}
		for _, f in ipairs(lib.CAMP_FEATURES) do
			if ns.db.campWant and ns.db.campWant[f.key] and not have[f.key] then missing[#missing + 1] = f.label end
		end
		return missing, key
	end

	local function Check()
		if not ns.db or not ns.db.camp or not ns.db.campMissing or not ns.ShowWhen("camp") or ns.InCombat() then return end
		local missing, key = ns.CampMissing()
		if not missing then lastKey = nil; return end
		if key == lastKey then return end
		lastKey = key
		if #missing > 0 then ns.Print("Camp Benefits without: " .. table.concat(missing, ", ") .. ".") end
	end

	local M = {}
	ns.modules[#ns.modules + 1] = M
	function M:Init()
		local f = CreateFrame("Frame")
		f:RegisterUnitEvent("UNIT_AURA", "player")
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
		local pending
		f:SetScript("OnEvent", function()
			if pending then return end
			pending = true
			C_Timer.After(1, function() pending = nil; Check() end) -- once the tooltip is filled
		end)
	end

	-- the settings: the timer row (UI.TimerRow) and the features to look for, two columns
	function ns.CampOptions(p, UI)
		local W = UI.CONTENT_W
		local HALF = math.floor(W / 2)
		UI.TimerRow(p, "Camp Benefits", "camp", "Campfire buff. Says when it's gone.")
		p:Add(select(2, UI.DBToggle(p, 0, p.y, W, "campMissing", "In chat: which of these the campfire lacks")) + 4)
		for i, f in ipairs(lib.CAMP_FEATURES) do
			local x = (i % 2 == 1) and 0 or HALF
			local _, h = UI.Toggle(p, x, p.y, HALF, f.label .. " (" .. f.what .. ")", nil,
				function() return ns.db.campWant and ns.db.campWant[f.key] end,
				function(v) ns.db.campWant = ns.db.campWant or {}; ns.db.campWant[f.key] = v and true or false; lastKey = nil end)
			if i % 2 == 0 or i == #lib.CAMP_FEATURES then p:Add(h + 2) end
		end
		p.campBottom = p.y
	end
end
