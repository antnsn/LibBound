-- LibBound Cleanse: group members (and pets) carrying a debuff you can remove, one click each, plus
-- a mouseover key per spell. Taken from Lightbound's Cleanse.lua (same settings, cl*, so a
-- paladin's settings carry over), for every class that removes debuffs. An addon calls, from one
-- of its files (its place in the .toc is the page's place in the options):
--   Bound.InstallCleanse(ns, {
--     title = "Dispel",                         -- frame title and options page (default "Cleanse")
--     buttons = {                               -- left click, right click, middle click; a key each
--       { list = { 527, 988 }, types = { Magic = true } },            -- Dispel Magic, best rank known
--       { list = { 528, 552 }, types = { Disease = true } },          -- Cure Disease, then Abolish
--     },
--     -- per rank instead: types = { { Poison = true, Disease = true }, { Poison = true, Disease = true, Magic = true } }
--     -- (types[i] for list[i]: Purify, then Cleanse)
--     page = false,                             -- optional: no page now; put ns.CleansePage in ns.optionPages yourself
--   })
-- The best known spell of each list (ns.BestRank) is the one cast, by name. Dispel types: Magic,
-- Curse, Disease, Poison. Settings: clEnabled, clSolo, clQuiet, clSound, clRows, clPets, clIgnore, clMode,
-- clPerRow, clCell, clNames, clRange, clBox (background and border, MINOR 76), clPoint, clKey (first button), clKey2, clKey3.
-- clQuiet (MINOR 44, on by default): the frame only shows in combat or when the scan finds someone
-- with a debuff to remove (or, MINOR 70, while auras are secret, as in a battleground: the grid then
-- stays up, since only its native cells can see debuffs). Out of combat it is hidden; a secure state driver ([combat] show) brings
-- it up when a fight starts, since secure frames can't be shown from Lua in combat.
-- `/<slash> ignore <debuff>` toggles a debuff the frame leaves alone.
--
-- Two presentations share one scanner (clMode):
--  * Grid (default): Decursive-style micro unit frames, one cell per group member, driven by two
--    SecureGroupHeaders (players, pets). Blizzard's secure code creates the cells, assigns their
--    unit attribute and lays them out, in combat too, so joins, leaves and raid-ID shifts never
--    leave a cell pointing at the wrong person. Clicking a cell casts on its unit, afflicted or
--    not, which still works when aura data is secret.
--    The debuff itself (type colour, icon, stacks) is drawn by Blizzard: every cell carries a
--    native AuraContainer (CustomAuraContainerTemplate) with one HARMFUL slot filtered to the
--    dispel types the known spells remove. Addon Lua cannot read aura data while restrictions
--    are active (combat, encounters), the container can. Its AuraButton is configured once in
--    initializeFrame (afterwards it is forbidden to us): a white texture tinted per dispel type
--    through a colour curve, the icon inset on top, the stack count. The container follows the
--    cell's unit attribute through an OnAttributeChanged hook. We still paint, from Lua, what
--    stays readable: class-coloured names, range/dead/offline alpha, the "best" border (only
--    when the scan can see it). Without AuraContainer support (or if any call fails) the cell
--    falls back to painting the scan result itself.
--  * List: rows mapped out of combat, afflicted units first, then the rest of the group as
--    invisible standby rows. The mapping is frozen in combat; alpha does the hiding. The list,
--    the tooltips, the sound and the afflicted count come from the Lua scan, so in combat they
--    only know what the client still lets addons read.
--
-- The keys click hidden macro buttons: cast on the mouseover unit (a cell, a row, any unit frame),
-- else the target. Override bindings are applied out of combat, deferred otherwise.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local ROW_W, ROW_H, TITLE_H, MAX_ROWS, GAP = 198, 22, 24, 10, 2
local CGAP = 6 -- between grid cells, room for the class outlines (MINOR 76; was 3); the list keeps GAP
local INSET = 8 -- room between the frame edge and the cells/rows (and the bottom)
local MAX_CELLS = 40 -- players or pets one header can hold (pre-created out of combat)
local CLICK = { "Click", "Right-click", "Middle-click" }
local KEYS = { "clKey", "clKey2", "clKey3" }
local TYPE_COLOR = {
	Poison = { 0.0, 0.6, 0.0 }, Disease = { 0.6, 0.4, 0.0 }, Magic = { 0.2, 0.6, 1.0 }, Curse = { 0.6, 0.0, 1.0 },
}
-- dispel type IDs the colour curve is evaluated with: Magic 1, Curse 2, Disease 3, Poison 4
local TYPE_ID = { Magic = 1, Curse = 2, Disease = 3, Poison = 4 }

lib.CLEANSE_DEFAULTS = {
	clEnabled = true, clSolo = true, clQuiet = true, clSound = true, clRows = 5, clPets = false, clIgnore = {},
	clMode = "Grid", clPerRow = 5, clCell = 22, clNames = false, clRange = true, clBox = true,
	clPoint = { "TOPLEFT", "UIParent", "CENTER", 285, 190 },
}

function lib.InstallCleanse(ns, cfg)
	local BUTTONS = cfg.buttons or {}
	local TITLE = cfg.title or "Cleanse"
	for k, v in pairs(lib.CLEANSE_DEFAULTS) do
		if ns.defaults[k] == nil then ns.defaults[k] = v end
	end

	local M = {}
	ns.modules[#ns.modules + 1] = M

	local isSecret = ns.IsSecret
	local RESTRICTED = _G.PP_RESTRICTED or "<restricted>" -- placeholder the client returns for hidden names
	local Clean = ns.Clean -- secrecy checked before any comparison (a secret value throws when compared)
	local function CleanName(v) v = Clean(v); if v == RESTRICTED then return nil end return v end
	local function Flag(fn, unit) local ok, v = pcall(fn, unit); return ok and Clean(v) or false end
	local utf8sub = rawget(string, "utf8sub") or string.sub
	local SLOT = ns.addonName:upper() .. "_CLEANSE"

	local frame, title, rows = nil, nil, {}
	local box                            -- the grid's box: follows the headers (AnchorBox)
	local header, petHeader              -- SecureGroupHeader (players) and SecureGroupPetHeader (pets)
	local placeholders = {}              -- plain cells drawn while the frames are unlocked
	local keyBtns, keyOwner, keyPending = {}, nil, nil
	local spells = {}                    -- per button: { name = spell name, types = {...} } or false
	local spell                          -- the first known spell's name (range checks, the title)
	local types                          -- every debuff type the known spells remove, or nil
	local afflicted = {}                 -- unit -> true from the last scan (for the sound)
	local hidden = {}                    -- unit -> true when the last scan met debuffs it could not read
	local auraSupport                    -- nil = untested, true/false = native AuraContainer usable
	local dispelCurve                    -- dispel type ID -> colour for the native cells (false = unavailable)
	local applied = {}                   -- header configuration from the last Layout
	local layoutNotified = false         -- told the user a Layout is waiting for combat to end
	local dirty, needLayout = false, false

	-- Picks each button's spell. Returns true when any changed.
	local function SpellsKey()
		local parts = {}
		for i = 1, #BUTTONS do parts[i] = spells[i] and spells[i].name or "-" end
		return table.concat(parts, "|")
	end
	local function PickSpells()
		local before = SpellsKey()
		spell, types = nil, nil
		for i, b in ipairs(BUTTONS) do
			local id, rank = ns.BestRank(b.list)
			local name = id and ns.SpellName(id)
			if name then
				local t = b.types or {}
				if type(t[1]) == "table" then t = t[rank] or t[#t] end
				spells[i] = { name = name, types = t }
				spell = spell or name
				types = types or {}
				for k in pairs(t) do types[k] = true end
			else
				spells[i] = false
			end
		end
		return SpellsKey() ~= before
	end
	-- which button removes this dispel type (for the tooltip)
	local function ButtonFor(dtype)
		for i = 1, #BUTTONS do
			if spells[i] and spells[i].types[dtype] then return i end
		end
	end

	-- Grid needs the secure header; without it (template missing) the list is all there is.
	local wantMode = function() return (ns.db.clMode == "List" or not header) and "List" or "Grid" end
	local laidOut -- the mode the frames were last laid out in; Update paints that one until Layout can run again
	local function Mode() return laidOut or wantMode() end
	local function Rows() return math.max(1, math.min(MAX_ROWS, ns.db.clRows or 5)) end
	-- cells per row: the setting, widened in a big group so the grid stays at most 5 rows high
	-- (MINOR 69): a 40-man raid at 3 per row was 14 rows. Widened to whole groups of 5 (10 per
	-- row: two raid groups a row), at most 10. Layout reruns on GROUP_ROSTER_UPDATE.
	local function PerRow()
		local per = math.max(1, math.min(10, ns.db.clPerRow or 5))
		local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
		if n > per * 5 then per = math.min(10, math.ceil(math.ceil(n / 5) / 5) * 5) end
		return per
	end
	local OOR_ALPHA = 0.2 -- out of range: nearly gone (MINOR 74; was 0.4)
	local function CellSize() return math.max(14, math.min(40, ns.db.clCell or 22)) end

	-- Spell range first, UnitInRange as the fallback; unreadable means in range.
	local function InRange(unit)
		if UnitIsUnit(unit, "player") then return true end
		local ok, r = pcall(function()
			if C_Spell and C_Spell.IsSpellInRange then return C_Spell.IsSpellInRange(spell, unit) end
		end)
		if ok and not isSecret(r) and r ~= nil then return r == true or r == 1 end
		if not UnitInRange then return true end
		local ok2, inR, checked = pcall(UnitInRange, unit)
		if not ok2 or isSecret(inR) or inR == nil then return true end
		if Clean(checked) == false then return true end
		return inR and true or false
	end

	-- Group units in display order: party = player, party1-4; raid = raid1..N by subgroup then index.
	-- Pets follow the players. Drives the scan, the sound and the list; the grid cells get their
	-- units from the secure headers.
	local function Units()
		local db, list, pets = ns.db, {}, {}
		if IsInRaid() then
			local order = {}
			for i = 1, GetNumGroupMembers() do
				local ok, _, _, sub = pcall(GetRaidRosterInfo, i)
				order[#order + 1] = { i = i, sub = (ok and Clean(sub)) or 9 }
			end
			table.sort(order, function(a, b) if a.sub ~= b.sub then return a.sub < b.sub end return a.i < b.i end)
			for _, o in ipairs(order) do
				list[#list + 1] = "raid" .. o.i
				if db.clPets then pets[#pets + 1] = "raidpet" .. o.i end
			end
		else
			list[1] = "player"
			if db.clPets then pets[1] = "pet" end
			for i = 1, GetNumSubgroupMembers() do
				list[#list + 1] = "party" .. i
				if db.clPets then pets[#pets + 1] = "partypet" .. i end
			end
		end
		for _, p in ipairs(pets) do list[#list + 1] = p end
		return list
	end

	-- "gone" (no such unit), "down" (offline, dead) or "ok".
	local function Status(unit)
		if not Flag(UnitExists, unit) then return "gone" end
		if not Flag(UnitIsConnected, unit) or Flag(UnitIsDeadOrGhost, unit) then return "down" end
		return "ok"
	end

	-- Removable debuffs on unit: { count, icon, type, names = {} } or nil. Secret types are skipped
	-- (and remembered in hidden[unit], so the tooltip can say why it knows nothing).
	local LearnIgnored -- below, with the native aura display (Scan feeds it ignored spell IDs)
	-- Auras the client keeps from addon Lua: in combat, and all the time in a battleground (seen in
	-- Alterac Valley, MINOR 70). Reading them then only throws ("cannot be accessed when secret"),
	-- so the scan stops and the native cells (AuraContainer) are what shows the debuffs.
	local function AurasSecret()
		if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then return false end
		local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
		return ok and v == true
	end

	local function Scan(unit)
		hidden[unit] = nil
		if not types or Status(unit) ~= "ok" then return nil end
		if AurasSecret() then hidden[unit] = true return nil end
		local ignore = ns.db.clIgnore or {}
		local found
		for i = 1, 40 do
			local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
			if not ok or not a then break end
			if isSecret(a.dispelName) then hidden[unit] = true end
			local dtype = Clean(a.dispelName)
			if dtype and types[dtype] then
				local name = CleanName(a.name)
				if name and ignore[strlower(name)] then
					LearnIgnored(strlower(name), Clean(a.spellId))
				else
					found = found or { count = 0, names = {} }
					found.count = found.count + 1
					found.icon = found.icon or Clean(a.icon)
					found.type = found.type or dtype
					local b = ButtonFor(dtype)
					local how = (#BUTTONS > 1 and b) and (", " .. CLICK[b]:lower()) or ""
					found.names[#found.names + 1] = (name or "?") .. " |cff999999(" .. dtype .. how .. ")|r"
				end
			end
		end
		return found
	end

	-- clQuiet: hidden out of combat while nobody needs a cleanse; the state driver shows it in combat
	local quietHidden = false
	local quietFitted -- group size and grid settings the hidden grid was last fitted to
	local function Quiet(on)
		if on == quietHidden then return end
		quietHidden = on
		if on then RegisterStateDriver(frame, "visibility", "[combat] show; hide")
		else UnregisterStateDriver(frame, "visibility") end
	end

	local function ShouldShow()
		if ns.unlocked then return true end
		return ns.db.clEnabled and spell ~= nil and (IsInGroup() or ns.db.clSolo)
	end

	local function ClassColor(unit)
		local ok, _, class = pcall(UnitClass, unit)
		class = ok and Clean(class)
		local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		if cc then return cc.r, cc.g, cc.b end
		return 0.8, 0.8, 0.8
	end

	-- The click attributes for each mouse button (1 left, 2 right, 3 middle). A macro with the unit
	-- written in, as Decursive does on Forever: type "spell" with a unit attribute cast on the player
	-- instead of the clicked member (MINOR 74). A cell's unit can change in combat, so grid cells
	-- default to @mouseover and the click guard (GuardClicks) writes the cell's unit in just before
	-- each click. "lb-spell<n>" keeps the spell name for that snippet. An invalid unit casts nothing.
	local function Macro(name, unit)
		return ("/cast [@%s,help,nodead] %s"):format(unit or "mouseover", name)
	end
	local function SetSpells(btn, unit)
		for i = 1, 3 do
			local s = spells[i]
			btn:SetAttribute("spell" .. i, nil)
			btn:SetAttribute("type" .. i, s and "macro" or nil)
			btn:SetAttribute("macrotext" .. i, s and Macro(s.name, unit) or nil)
			btn:SetAttribute("lb-spell" .. i, s and s.name or nil)
		end
	end

	-- Out of combat a grid cell whose player is out of range takes no click (MINOR 74). A secure
	-- wrapper on the cell's OnClick drops the click while the cell carries "lb-oor" and you are not
	-- in combat; the attribute is set out of combat, only on a change. In combat the wrapper lets
	-- every click through (attributes are locked there and may be stale), so the cell only dims.
	local clickGuard -- SecureHandlerBaseTemplate frame that owns the wrappers
	local GUARD = [[
		if self:GetAttribute("lb-oor") and SecureCmdOptionParse("[combat] 1; 0") ~= "1" then return false end
		local u = self:GetAttribute("unit")
		for i = 1, 3 do
			local s = self:GetAttribute("lb-spell" .. i)
			if s then
				self:SetAttribute("macrotext" .. i, "/cast [@" .. (u or "mouseover") .. ",help,nodead] " .. s)
			end
		end
	]]
	local function GuardClicks(cell)
		if cell.guarded or InCombatLockdown() or not SecureHandlerWrapScript then return end
		if not clickGuard then
			local ok, g = pcall(CreateFrame, "Frame", nil, frame, "SecureHandlerBaseTemplate")
			if not ok or not g then return end
			clickGuard = g
		end
		cell.guarded = pcall(SecureHandlerWrapScript, cell, "OnClick", clickGuard, GUARD) or nil
	end
	local function ClickOff(cell, off)
		if InCombatLockdown() or not cell.guarded or (cell.clickOff or false) == off then return end
		cell.clickOff = off or nil
		cell:SetAttribute("lb-oor", off or nil)
	end

	local function Map(btn, unit)
		if InCombatLockdown() then return end
		if unit and spell then
			SetSpells(btn, unit)
			btn:SetAttribute("unit", unit)
		else
			for i = 1, 3 do
				btn:SetAttribute("type" .. i, nil); btn:SetAttribute("spell" .. i, nil); btn:SetAttribute("macrotext" .. i, nil)
			end
			btn:SetAttribute("unit", nil)
		end
	end

	local function Tooltip(self)
		if ns.unlocked or not self.unit then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local r, g, b = ClassColor(self.unit)
		GameTooltip:AddLine(CleanName(UnitName(self.unit)) or self.unit, r, g, b)
		local d = self.data
		if d then
			for _, line in ipairs(d.names) do GameTooltip:AddLine(line, 1, 1, 1) end
		else
			-- restricted: the cell's native display may show a debuff the scan cannot read
			GameTooltip:AddLine(hidden[self.unit] and "Debuff details hidden right now" or "Nothing to remove", 0.6, 0.6, 0.6)
		end
		if self.oor then GameTooltip:AddLine("Out of range", 1, 0.3, 0.3) end
		for i = 1, #BUTTONS do
			if spells[i] then GameTooltip:AddLine(CLICK[i] .. ": " .. spells[i].name, 0.6, 0.9, 0.6) end
		end
		GameTooltip:Show()
	end

	-- List rows -----------------------------------------------------------------------------
	-- Standby rows (mapped but nothing to remove) take no clicks. EnableMouse is protected like
	-- Show/Hide (since 100: an earlier note here said it wasn't), so a fight keeps what was set before it.
	local function Clickable(row, on)
		if not InCombatLockdown() then row:EnableMouse(on) end
	end
	-- Visuals for one row; safe in combat (no Show/Hide/attribute calls).
	local function PaintRow(row, unit, d)
		if not unit then row:SetAlpha(0); Clickable(row, false); row.unit = nil; return end
		row.unit = unit
		if not d then row:SetAlpha(0); Clickable(row, false); row.data = nil; return end
		row.data = d
		Clickable(row, not ns.unlocked)
		row.name:SetText(CleanName(UnitName(unit)) or unit)
		row.name:SetTextColor(ClassColor(unit))
		row.icon:SetTexture(d.icon or 136207)
		row.count:SetText(d.count > 1 and ("x" .. d.count) or "")
		local c = TYPE_COLOR[d.type] or { 0.4, 0.4, 0.4 }
		row.bg:SetColorTexture(c[1], c[2], c[3], 0.45)
		row.oor = ns.db.clRange and not InRange(unit)
		row:SetAlpha(row.oor and OOR_ALPHA or 1)
	end

	local function MakeRow(i)
		local row = CreateFrame("Button", ns.addonName .. "CleanseRow" .. i, frame, "SecureActionButtonTemplate")
		row:SetSize(ROW_W - INSET * 2, ROW_H)
		row:SetPoint("TOPLEFT", INSET, -TITLE_H - (i - 1) * (ROW_H + GAP))
		row:RegisterForClicks(GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
		row:SetAttribute("checkselfcast", false)
		row:SetAttribute("checkfocuscast", false)
		row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ROW_H - 4, ROW_H - 4); row.icon:SetPoint("LEFT", 2, 0)
		row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		row.name = row:CreateFontString(nil, "OVERLAY")
		row.name:SetFont(ns.UI.F.narrow, 13, ""); row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
		row.name:SetPoint("RIGHT", -28, 0); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
		row.count = row:CreateFontString(nil, "OVERLAY")
		row.count:SetFont(ns.UI.F.narrow, 13, "OUTLINE"); row.count:SetPoint("RIGHT", -6, 0)
		row.count:SetTextColor(unpack(ns.UI.C.accent))
		ns.UI.Highlight(row)
		row:SetScript("OnEnter", function(self) if self.data then Tooltip(self) end end)
		row:SetScript("OnLeave", function() GameTooltip:Hide() end)
		row:SetAlpha(0)
		row:Hide()
		return row
	end

	-- Grid cells ----------------------------------------------------------------------------
	-- The secure headers create the cells (SecureActionButtonTemplate, named <header>UnitButtonN) and
	-- give them their unit. Visuals are added here the first time a cell is seen, out of combat.
	-- Layers, bottom to top: cell bg (clean grey, or the type colour in the fallback), the native
	-- AuraContainer (cell level + 2), then cell.top (+ 6) with the name and the "best" border, so
	-- the native icon never covers them.
	local function Edge(parent, p1, p2, w, h)
		local t = parent:CreateTexture(nil, "OVERLAY", nil, 2)
		t:SetColorTexture(1, 1, 1, 1)
		t:SetPoint(p1); t:SetPoint(p2)
		if w then t:SetWidth(w) else t:SetHeight(h) end
		return t
	end

	local function SetFonts(cell, size)
		local fontSize = math.max(8, math.floor(size * 0.45))
		cell.name:SetFont(ns.UI.F.narrow, fontSize, "OUTLINE")
		cell.count:SetFont(ns.UI.F.narrow, fontSize, "OUTLINE")
		-- the native count belongs to Blizzard once registered; it may refuse while auras are secret
		if cell.auraCount then pcall(cell.auraCount.SetFont, cell.auraCount, ns.UI.F.narrow, fontSize, "OUTLINE") end
	end

	-- Native aura display ---------------------------------------------------------------------
	-- Dispel types the known spells remove, as the container's candidate filter wants them.
	-- The ignore list is by name, but the container filters by spell ID: the IDs of ignored debuffs
	-- are learned from scans while auras are readable (db.clIgnoreIDs[name] = { [id] = true }). The
	-- client only honours excludeSpellIDs for spells that are never secret as auras.
	local NEVER_SECRET = Enum and Enum.SecrecyLevel and Enum.SecrecyLevel.NeverSecret or 0
	local function IgnoredIDs()
		local ids, list = {}, {}
		local names, learned = ns.db.clIgnore or {}, ns.db.clIgnoreIDs or {}
		for name, set in pairs(learned) do
			if names[name] then
				for id in pairs(set) do
					local ok, level = true, NEVER_SECRET
					if C_Secrets and C_Secrets.GetSpellAuraSecrecy then ok, level = pcall(C_Secrets.GetSpellAuraSecrecy, id) end
					if ok and not isSecret(level) and level == NEVER_SECRET and not ids[id] then
						ids[id] = true; list[#list + 1] = id
					end
				end
			end
		end
		table.sort(list)
		return list
	end

	local function TypeFilters()
		local t = {}
		for k in pairs(types or {}) do t[k] = true end -- no spell: an empty set shows nothing
		local f = { includeDispelTypes = t }
		local ex = IgnoredIDs()
		if #ex > 0 then
			-- the filter wants a set keyed by spell ID ({ [id] = true }), not a list
			f.excludeSpellIDs = {}
			for _, id in ipairs(ex) do f.excludeSpellIDs[id] = true end
		end
		return f
	end

	local function TypesKey()
		if not types then return "" end
		return (types.Magic and "M" or "") .. (types.Curse and "C" or "") .. (types.Poison and "P" or "")
			.. (types.Disease and "D" or "") .. ":" .. table.concat(IgnoredIDs(), ",")
	end

	local RefreshAuraFilters -- defined below the headers; called when the ignore list changes
	LearnIgnored = function(name, spellID)
		if not spellID then return end
		ns.db.clIgnoreIDs = ns.db.clIgnoreIDs or {}
		local set = ns.db.clIgnoreIDs[name]
		if set and set[spellID] then return end
		ns.db.clIgnoreIDs[name] = set or {}
		ns.db.clIgnoreIDs[name][spellID] = true
		if RefreshAuraFilters then RefreshAuraFilters() end
	end

	-- Dispel type ID -> colour, evaluated by Blizzard for each aura (the type itself stays secret).
	-- IDs: Magic 1, Curse 2, Disease 3, Poison 4, Enrage 9, Bleed 11. Step curve: each point holds
	-- until the next, so the types we never remove get explicit transparent points. Built from
	-- every type this class can remove, so it is the same for every cell.
	local function Curve()
		if dispelCurve == nil then
			local ok, curve = pcall(function()
				local c = C_CurveUtil.CreateColorCurve()
				c:SetType(Enum.LuaCurveType.Step)
				local clear = CreateColor(0, 0, 0, 0)
				local all = {}
				for _, b in ipairs(BUTTONS) do
					local t = b.types or {}
					for _, set in ipairs(type(t[1]) == "table" and t or { t }) do
						for k in pairs(set) do all[k] = true end
					end
				end
				c:AddPoint(0, clear)
				for _, name in ipairs({ "Magic", "Curse", "Disease", "Poison" }) do
					local v = TYPE_COLOR[name]
					c:AddPoint(TYPE_ID[name], all[name] and CreateColor(v[1], v[2], v[3], 0.9) or clear)
				end
				c:AddPoint(5, clear) -- everything above, Enrage and Bleed included
				c:AddPoint(11, clear)
				return c
			end)
			dispelCurve = ok and curve or false
		end
		return dispelCurve or nil
	end

	-- Runs once, inside AddAuraSlot: the only moment the AuraButton is ours to configure. Its
	-- regions must be its own descendants; anchoring to the container (which fills the cell) makes
	-- later cell resizes follow without touching the button again.
	local function InitAuraButton(cell, c, ab)
		ab:EnableMouse(false) -- clicks belong to the secure cell
		ab:ClearAllPoints(); ab:SetAllPoints(c)
		local bg = ab:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints(ab)
		bg:SetColorTexture(1, 1, 1, 1) -- white, tinted per dispel type by Blizzard
		local opts = {
			showWhenHarmful = true, showWithoutDispelType = false,
			style = Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset,
		}
		opts.customDispelColorCurve = Curve() -- without it Blizzard's own debuff colours apply
		ab:ClearDispelTypeTextures()
		ab:AddDispelTypeTexture(bg, opts)
		local icon = ab:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", 1, -1); icon:SetPoint("BOTTOMRIGHT", -1, 1) -- type colour shows as a frame
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		ab:SetIcon(icon)
		local count = ab:CreateFontString(nil, "OVERLAY")
		count:SetFont(ns.UI.F.narrow, math.max(8, math.floor(CellSize() * 0.45)), "OUTLINE")
		count:SetPoint("BOTTOMRIGHT", -1, 0)
		count:SetTextColor(unpack(ns.UI.C.accent))
		ab:SetApplicationCount(count) -- the aura's stacks (the fallback showed the number of debuffs)
		cell.auraCount = count
	end

	-- Points the container at the cell's unit. Disabling first clears the slot, so the old
	-- unit's debuff never shows on the new one. Called from the attribute hook, in combat too.
	local function SetAuraUnit(cell, unit)
		local c = cell.aura
		if not c then return end
		if type(unit) ~= "string" or unit == "" then unit = "none" end
		if cell.auraUnit == unit then return end -- the header re-sets attributes on every layout
		cell.auraUnit = unit
		pcall(c.SetEnabled, c, false)
		pcall(c.SetUnit, c, unit)
		pcall(c.SetEnabled, c, true)
	end

	-- Feature detection, once: the template lives in a load-on-demand Blizzard addon.
	local function AuraSupported()
		if auraSupport == nil then
			if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn
				and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
				pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
			end
			auraSupport = (C_UnitAuras ~= nil and C_CurveUtil ~= nil and CreateColor ~= nil and Enum ~= nil
				and Enum.CustomAuraButtonDispelTypeTextureStyle ~= nil and Enum.LuaCurveType ~= nil) and true or false
		end
		return auraSupport
	end

	-- Gives a secure cell its native aura display. Out of combat only; any failure turns the
	-- feature off for every cell, which then paint from the scan.
	local function AttachAuras(cell)
		if cell.aura ~= nil or not AuraSupported() or InCombatLockdown() then return end
		local c
		local ok = pcall(function()
			c = CreateFrame("AuraContainer", nil, cell, "CustomAuraContainerTemplate")
			c:SetAllPoints(cell)
			c:SetFrameLevel(cell:GetFrameLevel() + 2)
			c:EnableMouse(false)
			c:AddAuraSlot(SLOT, "HARMFUL", {
				sortMethod = 0, sortDirection = 0, -- AuraContainerSortMethod.Default, AuraContainerSortDirection.Normal
				candidateFilters = TypeFilters(),
				-- Blizzard runs this through securecall, which swallows errors: success is judged by
				-- cell.auraCount, set as its last step
				initializeFrame = function(ab) pcall(InitAuraButton, cell, c, ab) end,
			})
			c:SetUnit("none")
			c:SetShown(true)
			c:SetEnabled(true)
		end)
		if not ok or not cell.auraCount then
			if c then pcall(c.SetEnabled, c, false); pcall(c.Hide, c) end
			cell.aura, cell.auraCount = false, nil
			auraSupport = false
			return
		end
		cell.aura, cell.auraTypes = c, TypesKey()
		-- SecureGroupHeader reassigns "unit" in combat as well; follow it
		cell:HookScript("OnAttributeChanged", function(self, name, value)
			if name == "unit" then SetAuraUnit(self, value) end
		end)
		SetAuraUnit(cell, cell:GetAttribute("unit"))
	end

	-- New spell, new dispel types. Out of combat (ConfigureHeader).
	local function UpdateAuraFilters(cell)
		local c = cell.aura
		if not c or cell.auraTypes == TypesKey() then return end
		if pcall(c.SetAuraSlotCandidateFilters, c, SLOT, TypeFilters()) then cell.auraTypes = TypesKey() end
	end

	-- every cell of both headers; out of combat only (filters are part of the layout)
	local filtersPending = false
	RefreshAuraFilters = function()
		if InCombatLockdown() then filtersPending = true return end
		filtersPending = false
		for _, h in ipairs({ header, petHeader }) do
			if h then for _, cell in ipairs({ h:GetChildren() }) do UpdateAuraFilters(cell) end end
		end
	end
	ns.CleanseIgnoreChanged = function() RefreshAuraFilters() end

	local function Style(cell, secure)
		if secure then
			cell:RegisterForClicks(GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
		end
		cell.bg = cell:CreateTexture(nil, "BACKGROUND"); cell.bg:SetAllPoints()
		cell.bg:SetColorTexture(unpack(ns.UI.C.cell))
		cell.icon = cell:CreateTexture(nil, "ARTWORK")
		cell.icon:SetPoint("TOPLEFT", 1, -1); cell.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		cell.icon:Hide()
		cell.top = CreateFrame("Frame", nil, cell) -- above the native display; takes no mouse
		cell.top:SetAllPoints()
		cell.top:SetFrameLevel(cell:GetFrameLevel() + 6)
		cell.name = cell.top:CreateFontString(nil, "OVERLAY")
		cell.name:SetPoint("CENTER"); cell.name:SetWordWrap(false)
		cell.count = cell.top:CreateFontString(nil, "OVERLAY", nil)
		cell.count:SetPoint("BOTTOMRIGHT", -1, 0)
		cell.count:SetTextColor(unpack(ns.UI.C.accent))
		local top = cell.top
		cell.edges = {
			Edge(top, "TOPLEFT", "TOPRIGHT", nil, 1), Edge(top, "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1),
			Edge(top, "TOPLEFT", "BOTTOMLEFT", 1), Edge(top, "TOPRIGHT", "BOTTOMRIGHT", 1),
		}
		cell.SetBorder = function(self, on) for _, e in ipairs(self.edges) do e:SetAlpha(on and 1 or 0) end end
		cell:SetBorder(false)
		-- an outline just outside the cell in the member's class colour, as Decursive does; 2 px on your
		-- own cell (MINOR 75). Outside, so the "best" border inside stays readable.
		local me = CreateFrame("Frame", nil, top, "BackdropTemplate")
		me:SetPoint("TOPLEFT", -1, 1); me:SetPoint("BOTTOMRIGHT", 1, -1)
		me:Hide()
		cell.me = me
		SetFonts(cell, CellSize())
		ns.UI.Highlight(cell, 0.12)
		cell:SetScript("OnEnter", Tooltip)
		cell:SetScript("OnLeave", function() GameTooltip:Hide() end)
		if secure then AttachAuras(cell) end
	end

	-- Visuals for one cell; safe in combat. `best` marks the unit with the most debuffs. With the
	-- native display active the debuff look is Blizzard's; Lua only adds name, border and alpha.
	local function PaintCell(cell, d, best)
		local unit, db = cell.unit, ns.db
		cell.data = d
		if cell.me then
			local ok, mine = pcall(UnitIsUnit, unit, "player")
			local edge = (ok and not isSecret(mine) and mine) and 3 or 2 -- MINOR 76; was 2 and 1
			if cell.meEdge ~= edge then
				cell.meEdge = edge
				cell.me:SetPoint("TOPLEFT", -edge, edge); cell.me:SetPoint("BOTTOMRIGHT", edge, -edge)
				cell.me:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = edge })
			end
			cell.me:SetBackdropBorderColor(ClassColor(unit))
			cell.me:Show()
		end
		local status = Status(unit)
		if db.clNames and CellSize() >= 26 then
			local name = CleanName(UnitName(unit))
			cell.name:SetText(name and utf8sub(name, 1, 3) or "")
			cell.name:SetTextColor(ClassColor(unit))
		else
			cell.name:SetText("")
		end
		if d and not cell.aura then
			local c = TYPE_COLOR[d.type] or { 0.4, 0.4, 0.4 }
			cell.bg:SetColorTexture(c[1], c[2], c[3], 0.9)
			cell.icon:SetTexture(d.icon or 136207); cell.icon:Show()
			cell.count:SetText(d.count > 1 and d.count or "")
		else
			cell.bg:SetColorTexture(unpack(ns.UI.C.cell)); cell.icon:Hide(); cell.count:SetText("")
		end
		cell:SetBorder(d and best or false)
		if status ~= "ok" then cell.oor = nil; cell:SetAlpha(0.25); cell:SetBorder(false); ClickOff(cell, false); return end
		cell.oor = db.clRange and not InRange(unit)
		cell:SetAlpha(cell.oor and OOR_ALPHA or 1)
		ClickOff(cell, cell.oor)
	end

	-- Paints every cell the header currently shows, reading the unit the header gave it (it may
	-- have been reassigned in combat). Cells are pre-created and styled by ConfigureHeader; should
	-- one still lack visuals, textures and font strings may be created in combat (not protected).
	local function PaintHeader(h, hits, best)
		for _, cell in ipairs({ h:GetChildren() }) do
			if cell:IsShown() then
				if not cell.bg then pcall(Style, cell, true)
				elseif cell.aura == nil and not InCombatLockdown() then AttachAuras(cell) end -- styled in combat
				local unit = cell:GetAttribute("unit")
				cell.unit = unit
				if unit then
					local d = hits[unit]
					if d == nil then d = Scan(unit) end
					PaintCell(cell, d or nil, unit == best)
				end
			end
		end
	end

	-- Secure headers -------------------------------------------------------------------------
	-- Runs in the restricted environment for every new cell, with self = the cell.
	local function InitSnippet()
		local size = CellSize()
		local code = ("self:SetWidth(%d) self:SetHeight(%d)\n"):format(size, size)
		code = code .. 'self:SetAttribute("checkselfcast", false) self:SetAttribute("checkfocuscast", false)\n'
		for i = 1, 3 do
			if spells[i] then
				code = code .. ('self:SetAttribute("type%d", "macro") self:SetAttribute("macrotext%d", %q) self:SetAttribute("lb-spell%d", %q)\n')
					:format(i, i, Macro(spells[i].name), i, spells[i].name)
			end
		end
		return code
	end

	-- Attributes the header reads once: who to show, in what order, and how to flow them. With
	-- point LEFT the units run left to right and each new header "column" is a new row below.
	local function MakeHeader(name, template)
		local ok, h = pcall(CreateFrame, "Frame", name, frame, template)
		if not ok or not h or not h:GetScript("OnEvent") then
			if ok and h then h:Hide() end
			return nil
		end
		h:Hide()
		h:SetAttribute("showParty", true)
		h:SetAttribute("showRaid", true)
		h:SetAttribute("showPlayer", true)
		h:SetAttribute("groupBy", "GROUP")
		h:SetAttribute("groupingOrder", "1,2,3,4,5,6,7,8") -- ConfigureHeader puts your own group first
		h:SetAttribute("sortMethod", "INDEX")
		h:SetAttribute("point", "LEFT")
		h:SetAttribute("xOffset", CGAP)
		h:SetAttribute("yOffset", 0)
		h:SetAttribute("columnAnchorPoint", "TOP")
		h:SetAttribute("template", "SecureActionButtonTemplate")
		return h
	end

	-- Cell size, spells and row length. Out of combat only. Existing cells are updated directly;
	-- the snippet covers cells the header creates later. unitsPerColumn goes last: every attribute
	-- change makes a visible header lay itself out again.
	-- Raid groups in the grid: your own group first, then the ones after it, wrapping round (as
	-- Decursive orders them; MINOR 72). Party: 1..8, which is just the party.
	local function GroupOrder()
		local mine = 1
		if IsInRaid() and GetRaidRosterInfo then
			for i = 1, 40 do
				local ok, name, _, sub = pcall(GetRaidRosterInfo, i)
				if ok and name and not isSecret(sub) and type(sub) == "number" and UnitIsUnit("raid" .. i, "player") then
					mine = sub
					break
				end
			end
		end
		local t = {}
		for k = 0, 7 do t[#t + 1] = (mine - 1 + k) % 8 + 1 end
		return table.concat(t, ",")
	end

	local function ConfigureHeader(h)
		local size, per = CellSize(), PerRow()
		if h == header then h:SetAttribute("groupingOrder", GroupOrder()) end
		h:SetAttribute("initialConfigFunction", InitSnippet())
		h:SetAttribute("showSolo", ns.db.clSolo and true or false)
		for _, cell in ipairs({ h:GetChildren() }) do
			cell:SetSize(size, size)
			SetSpells(cell)
			GuardClicks(cell)
			if cell.bg then
				SetFonts(cell, size)
				if cell.aura == nil then AttachAuras(cell) end -- styled in combat earlier
				UpdateAuraFilters(cell)
			end
		end
		h:SetAttribute("columnSpacing", CGAP)
		h:SetAttribute("maxColumns", math.ceil(40 / per))
		h:SetAttribute("unitsPerColumn", per) -- before the pre-creation below lays the cells out
		-- Pre-create every child now (out of combat): a negative startingIndex makes the header build
		-- buttons for the indices below 1 as well, so a member who joins mid-fight gets a cell that
		-- already has its visuals. Same trick as oUF/ShadowedUF.
		-- The header only lays out while it is visible, so a hidden frame (at login) is shown,
		-- transparent, for the moment it takes; only a run that could build counts as done.
		if not h.preallocated then
			local wasHidden = not frame:IsShown()
			if wasHidden then frame:SetAlpha(0); frame:Show() end
			h:SetAttribute("startingIndex", -(MAX_CELLS - 1))
			h:Show()
			h.preallocated = h:IsVisible() and true or nil
			h:SetAttribute("startingIndex", 1)
			for _, cell in ipairs({ h:GetChildren() }) do
				if not cell.bg then Style(cell, true) end
				GuardClicks(cell)
			end
			if wasHidden then frame:Hide(); frame:SetAlpha(1) end
		end
		-- The header adds anchors to its cells but never clears the old ones: a cell that started a
		-- row in an earlier layout keeps its old anchor beside the cell before it, and the rows came
		-- out as a staircase (MINOR 73). Clear them, then lay out once more.
		for _, cell in ipairs({ h:GetChildren() }) do cell:ClearAllPoints() end
		h:SetAttribute("unitsPerColumn", per)
	end

	local function Applied()
		return applied.mode == wantMode() and applied.size == CellSize() and applied.per == PerRow()
			and applied.spells == SpellsKey() and applied.pets == (ns.db.clPets and true or false)
			and applied.solo == (ns.db.clSolo and true or false) and applied.order == GroupOrder()
	end

	-- The headers size themselves when they lay out; the frame wraps them. Out of combat only.
	-- the title: a lone spell's name when it fits the frame, else the page title ("Decurse" over
	-- "Remove Lesser Curse" in a five-cell grid)
	local function SetTitle(text)
		title:SetText(text)
		if text ~= TITLE and title:GetStringWidth() > frame:GetWidth() - INSET * 2 then title:SetText(TITLE) end
	end

	-- Grid: the box is drawn by `box`, anchored to the headers' bottom right, so it grows with the
	-- cells when the group grows in combat, where the frame itself can't be resized (MINOR 71: in
	-- Alterac Valley rows hung outside the box). List: the frame draws its own box.
	local boxMode
	local compact -- solo or a short row: the box hugs the cells, no title, as Decursive's (MINOR 90)
	local PAD = 4 -- compact: room round the cells
	local function AnchorBox()
		if InCombatLockdown() or not box then return end
		local grid = Mode() == "Grid" and header ~= nil and not ns.unlocked -- unlocked: placeholders, the frame's box
		local last = (grid and petHeader and petHeader:IsShown() and petHeader:GetHeight() > 1) and petHeader or header
		local key = (grid and (last == petHeader and "pet" or "grid") or "list") .. (ns.db.clBox == false and "-bare" or "") .. (ns.unlocked and "-unlocked" or "") .. ((grid and compact) and "-compact" or "")
		title:SetShown(not (grid and compact)) -- list and unlocked always keep it
		if key == boxMode then return end
		boxMode = key
		if ns.db.clBox == false and not ns.unlocked then -- no background or border (MINOR 76); unlocked keeps it to place the frame
			box:Hide()
			frame:SetBackdrop(nil)
		elseif grid then
			frame:SetBackdrop(nil)
			ns.UI.Box(box, 0.85)
			box:ClearAllPoints()
			box:SetPoint("TOPLEFT", frame, "TOPLEFT")
			if compact then -- follows the cells: grows with members joining in combat
				box:SetPoint("RIGHT", header, "RIGHT", PAD, 0)
				box:SetPoint("BOTTOM", last, "BOTTOM", 0, -PAD)
			else
				box:SetPoint("RIGHT", frame, "RIGHT") -- at least the frame's width (the title)
				box:SetPoint("BOTTOM", last, "BOTTOM", 0, -INSET)
			end
			box:Show()
		else
			box:Hide()
			ns.UI.Box(frame, 0.85)
		end
	end

	local function FitFrame()
		if InCombatLockdown() or not header then return end
		-- one or two cells: no title and a tight box (MINOR 90). Unlocked keeps the full frame
		local was = compact
		compact = not ns.unlocked and Mode() == "Grid" and header:GetWidth() < 72 - INSET * 2
		if compact ~= was then
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", compact and PAD or INSET, compact and -PAD or -TITLE_H)
		end
		AnchorBox()
		-- as wide as a full row, so members joining in combat fill the row inside the box (the
		-- height follows by itself: AnchorBox)
		local per = PerRow()
		local w, h = math.max(header:GetWidth(), per * CellSize() + (per - 1) * CGAP), math.max(header:GetHeight(), CellSize())
		if petHeader and petHeader:IsShown() and petHeader:GetHeight() > 1 then
			w = math.max(w, petHeader:GetWidth())
			h = h + CGAP + petHeader:GetHeight()
		end
		if compact then
			frame:SetSize(PAD * 2 + header:GetWidth(), PAD * 2 + h)
		else
			frame:SetSize(math.max(72, INSET * 2 + w), TITLE_H + h + INSET)
		end
	end

	-- Layout --------------------------------------------------------------------------------
	-- five fake members while unlocked, coloured with the types this class removes
	local sample = {}
	for _, b in ipairs(BUTTONS) do
		local t = b.types or {}
		t = type(t[1]) == "table" and t[#t] or t
		for _, name in ipairs({ "Poison", "Magic", "Disease", "Curse" }) do
			if t[name] then sample[#sample + 1] = name end
		end
	end
	local ICON = { Poison = 136207, Magic = 136118, Disease = 136127, Curse = 136139 }
	local PLACEHOLDER = {
		{ "Partymember", "WARRIOR" }, { "Healer", "PRIEST" }, { "Ranged", "MAGE" }, { "Tank", "PALADIN" }, { "Rogue", "ROGUE" },
	}
	for i = 1, 3 do
		local t = sample[i] or sample[1]
		if t then PLACEHOLDER[i][3], PLACEHOLDER[i][4], PLACEHOLDER[i][5] = ICON[t], t, i == 2 and 2 or 1 end
	end

	local function PlaceholderGrid()
		for i, cell in ipairs(placeholders) do
			local s = PLACEHOLDER[i]
			if s and cell:IsShown() then
				cell.name:SetText(ns.db.clNames and CellSize() >= 26 and s[1]:sub(1, 3) or "")
				local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[s[2]]
				if cc then cell.name:SetTextColor(cc.r, cc.g, cc.b) end
				if s[3] then
					local c = TYPE_COLOR[s[4]]
					cell.bg:SetColorTexture(c[1], c[2], c[3], 0.9)
					cell.icon:SetTexture(s[3]); cell.icon:Show()
					cell.count:SetText(s[5] > 1 and s[5] or "")
				else
					cell.bg:SetColorTexture(unpack(ns.UI.C.cell)); cell.icon:Hide(); cell.count:SetText("")
				end
				cell:SetBorder(i == 2)
				cell:SetAlpha(1)
			end
		end
	end

	local function PlaceholderList()
		for i, row in ipairs(rows) do
			local s = PLACEHOLDER[i]
			if s and s[3] and i <= Rows() then
				row.name:SetText(s[1])
				local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[s[2]]
				if cc then row.name:SetTextColor(cc.r, cc.g, cc.b) end
				row.icon:SetTexture(s[3])
				row.count:SetText(s[5] > 1 and ("x" .. s[5]) or "")
				local c = TYPE_COLOR[s[4]]
				row.bg:SetColorTexture(c[1], c[2], c[3], 0.45)
				row:SetAlpha(1)
			else
				row:SetAlpha(0)
			end
			row.data = nil
		end
	end

	-- Mode, sizes, header options and list attributes. Out of combat only; in combat it is
	-- deferred to PLAYER_REGEN_ENABLED (and announced once if an option is waiting).
	function M:Layout()
		quietFitted = nil -- roster, pets or settings changed: refit a hidden grid on the next update
		if not frame then return end
		if InCombatLockdown() then
			if not layoutNotified and not Applied() then
				layoutNotified = true
				ns.Print(TITLE:lower() .. " layout changes after combat.")
			end
			return
		end
		layoutNotified = false
		laidOut = wantMode()
		AnchorBox() -- grid and list draw their box differently
		local grid = laidOut == "Grid"
		local placeholder = ns.unlocked
		-- list rows
		local n = (not grid) and Rows() or 0
		for i = 1, MAX_ROWS do
			local row = rows[i]
			if i <= n then
				if placeholder then Map(row, nil); row:EnableMouse(false); row.unit, row.data = nil, nil end
				row:Show()
			else
				Map(row, nil); row:EnableMouse(false); row.unit, row.data = nil, nil
				row:Hide()
			end
		end
		-- headers: the live grid. Hidden headers hide their cells too.
		local live = grid and not placeholder
		if header then
			if live then
				if not Applied() or not header:IsShown() then ConfigureHeader(header) end
				header:Show()
			else
				header:Hide()
			end
		end
		if petHeader then
			if live and ns.db.clPets then
				if not Applied() or not petHeader:IsShown() then ConfigureHeader(petHeader) end
				petHeader:Show()
			else
				petHeader:Hide()
			end
		end
		applied = { mode = laidOut, size = CellSize(), per = PerRow(), spells = SpellsKey(), pets = ns.db.clPets and true or false, order = GroupOrder(),
			solo = ns.db.clSolo and true or false }
		local size, per = CellSize(), PerRow()
		for i = 1, #PLACEHOLDER do
			local cell = placeholders[i]
			if grid and placeholder then
				if not cell then
					cell = CreateFrame("Button", nil, frame)
					Style(cell, false)
					cell:EnableMouse(false)
					placeholders[i] = cell
				end
				local col, row = (i - 1) % per, math.floor((i - 1) / per)
				cell:ClearAllPoints()
				cell:SetPoint("TOPLEFT", INSET + col * (size + CGAP), -TITLE_H - row * (size + CGAP))
				cell:SetSize(size, size)
				SetFonts(cell, size)
				cell:Show()
			elseif cell then
				cell:Hide()
			end
		end
		-- frame size
		if not grid then
			frame:SetSize(ROW_W, TITLE_H + n * (ROW_H + GAP) - GAP + INSET)
		elseif placeholder then
			local count = #PLACEHOLDER
			local cols, rws = math.min(count, per), math.ceil(count / per)
			frame:SetSize(math.max(72, INSET * 2 + cols * (size + CGAP) - CGAP), TITLE_H + rws * (size + CGAP) - CGAP + INSET)
		else
			FitFrame()
		end
	end

	-- Update --------------------------------------------------------------------------------
	function M:Update()
		if not frame then return end
		local db = ns.db
		local combat = InCombatLockdown()
		local grid = Mode() == "Grid"
		if ns.unlocked and not combat then
			AnchorBox()
			Quiet(false)
			frame:Show(); frame:SetAlpha(1)
			title:SetText(TITLE); title:Show()
			if grid then PlaceholderGrid() else PlaceholderList() end
			return
		end
		if not combat then
			if not ShouldShow() then
				Quiet(false)
				frame:Hide()
				wipe(afflicted)
				return
			end
			if not db.clQuiet then
				Quiet(false)
				frame:Show() -- a hidden header lays itself out when it becomes visible
			end
		elseif not frame:IsShown() then
			return
		end

		-- full scan: which units carry something removable (also drives the sound)
		local units, hits, now = Units(), {}, {}
		local total, best, bestN = 0, nil, 0
		for _, u in ipairs(units) do
			local d = Scan(u)
			hits[u] = d or false
			if d then
				total = total + 1
				now[u] = true
				if d.count > bestN then best, bestN = u, d.count end
				if not afflicted[u] and db.clSound and spell then
					PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
				end
			end
		end
		afflicted = now
		if not combat and db.clQuiet then
			-- hidden until a fight or a debuff; the rows and cells are still kept up to date below.
			-- With secret auras the scan sees nothing, so nothing tells us it's safe to hide: the
			-- grid stays up and its native cells show who has a debuff.
			if total == 0 and not (grid and auraSupport and AurasSecret()) then
				-- a hidden header doesn't lay itself out: when the group or the grid changed, show it
				-- unseen for a moment so the frame fits it before a fight reveals it
				local fit = #units .. ":" .. tostring(db.clCell) .. ":" .. tostring(PerRow()) .. ":" .. tostring(db.clPets)
				if grid and fit ~= quietFitted then
					frame:SetAlpha(0); frame:Show(); FitFrame(); frame:Hide(); frame:SetAlpha(1)
					quietFitted = fit
				end
				Quiet(true)
				if frame:IsShown() then frame:Hide() end -- the driver hides on register; this covers the rest
			else
				Quiet(false); frame:Show()
			end
		end

		local text = #BUTTONS == 1 and spell or TITLE
		if grid then
			if header then PaintHeader(header, hits, best) end
			if petHeader and petHeader:IsShown() then PaintHeader(petHeader, hits, best) end
			frame:SetAlpha(1)
			if not combat then FitFrame() end -- the header may have grown or shrunk since the last Layout
			SetTitle(text)
			return
		end

		-- list: re-map out of combat (afflicted first, then standby units), paint only in combat
		local n = Rows()
		if not combat then
			local order = {}
			for _, u in ipairs(units) do if hits[u] then order[#order + 1] = u end end
			for _, u in ipairs(units) do if not hits[u] then order[#order + 1] = u end end
			for i, row in ipairs(rows) do
				local u = i <= n and order[i] or nil
				Map(row, u)
				PaintRow(row, u, u and hits[u] or nil)
			end
		else
			for _, row in ipairs(rows) do
				if row:IsShown() then PaintRow(row, row.unit, row.unit and hits[row.unit] or nil) end
			end
		end
		local shown = 0
		for _, row in ipairs(rows) do if row:IsShown() and row.data then shown = shown + 1 end end
		if total > shown then text = text .. ("  |cffff5555+%d more|r"):format(total - shown) end
		if combat and total > shown then text = text .. " |cff999999(fixed in combat)|r" end
		title:SetText(text)
		frame:SetAlpha(total > 0 and 1 or 0) -- alpha, not Hide: the rows must stay usable in combat
	end

	-- Keys ----------------------------------------------------------------------------------
	local function KeyName(i) return ns.addonName .. "CleanseKeyButton" .. (i > 1 and i or "") end
	local function ConfigureKeys()
		if InCombatLockdown() then return end
		for i, btn in pairs(keyBtns) do
			local s = spells[i]
			btn:SetAttribute("type", s and "macro" or nil)
			btn:SetAttribute("macrotext", s and ("/cast [@mouseover,help,nodead][help,nodead] %s"):format(s.name) or nil)
		end
	end

	function ns.ApplyCleanseKey()
		if not keyOwner then return end
		if InCombatLockdown() then keyPending = true return end
		ConfigureKeys()
		ClearOverrideBindings(keyOwner)
		for i = 1, #BUTTONS do
			local key = ns.db[KEYS[i]]
			if key and spells[i] then SetOverrideBindingClick(keyOwner, true, key, KeyName(i), "LeftButton") end
		end
		keyPending = false
	end

	-- `/<slash> ignore <debuff>`: the frame leaves it alone (again: stops)
	if ns.commands and not ns.commands.ignore then
		ns.commands.ignore = { fn = function(arg)
			local db = ns.db
			db.clIgnore = db.clIgnore or {}
			if arg and arg ~= "" then
				arg = arg:lower()
				db.clIgnore[arg] = not db.clIgnore[arg] or nil
				ns.Print(TITLE:lower() .. " frame " .. (db.clIgnore[arg] and "ignores" or "no longer ignores") .. " '" .. arg .. "'")
				if ns.CleanseIgnoreChanged then ns.CleanseIgnoreChanged() end
			else
				local names = {}
				for k in pairs(db.clIgnore) do names[#names + 1] = k end
				table.sort(names)
				ns.Print("ignored debuffs: " .. (#names > 0 and table.concat(names, ", ") or "none") .. ". "
					.. ns.cfg.slash[1] .. " ignore <name> toggles one.")
			end
		end, help = "ignore <debuff>: the " .. TITLE .. " frame ignores it (again: stops)" }
		-- the space-free alias (/lbignore) the other commands got from InstallSlash
		local key = ns.addonName:upper() .. "IGNORE"
		if ns.cfg and ns.cfg.slash and not SlashCmdList[key] then
			_G["SLASH_" .. key .. "1"] = ns.cfg.slash[1] .. "ignore"
			SlashCmdList[key] = function(rest) ns.commands.ignore.fn(strtrim(rest or "")) if ns.Refresh then ns.Refresh() end end
		end
	end

	-- `/<slash> cleanse`: what the frame sees, for finding faults in game (MINOR 68). Prints and
	-- saves to ns.db.clProbe (written at /reload or logout). Reads only; changes nothing.
	if ns.commands and not ns.commands.cleanse then
		ns.commands.cleanse = { fn = function()
			local out = {}
			local function L(fmt, ...) out[#out + 1] = string.format(fmt, ...) end
			local function S(v) if isSecret(v) then return "<secret>" end return tostring(v) end
			local function Try(fn, ...) local ok, v = pcall(fn, ...) if ok then return v end return "err " .. tostring(v) end
			L("LibBound %s, %s, combat %s, group %s/%s, quiet %s", tostring(select(2, LibStub:GetLibrary("LibBound-1.0"))), ns.addonName,
				S(InCombatLockdown()), S(IsInGroup()), S(IsInRaid()), S(quietHidden))
			L("aurasSecret %s", C_Secrets and C_Secrets.ShouldAurasBeSecret and S(Try(C_Secrets.ShouldAurasBeSecret)) or "n/a")
			local secret = AurasSecret()
			for i = 1, #BUTTONS do
				local sp = spells[i]
				local t = {}
				if sp then for k in pairs(sp.types) do t[#t + 1] = k end end
				L("button %d: %s [%s] key %s", i, sp and sp.name or "none known", table.concat(t, ","), tostring(ns.db[KEYS[i]]))
			end
			local tt = {}
			for k in pairs(types or {}) do tt[#tt + 1] = k end
			L("types [%s], enabled %s, mode %s/%s, auraSupport %s, curve %s", table.concat(tt, ","), tostring(ns.db.clEnabled),
				tostring(wantMode()), tostring(laidOut), tostring(auraSupport), dispelCurve == nil and "unbuilt" or tostring(dispelCurve and true))
			L("frame shown %s visible %s, header %s shown %s, applied spells %s", S(frame:IsShown()), S(frame:IsVisible()),
				tostring(header ~= nil), header and S(header:IsShown()) or "-", tostring(applied.spells))
			for _, h in ipairs({ header, petHeader }) do
				if h then
					for n, cell in ipairs({ h:GetChildren() }) do
						if cell:IsShown() then
							local unit = cell:GetAttribute("unit")
							L("cell %d unit %s name %s: type1 %s macro1 %s, guarded %s oor %s, aura %s auraUnit %s count %s, alpha %.2f",
								n, tostring(unit), unit and S(Try(UnitName, unit)) or "-",
								tostring(cell:GetAttribute("type1")), tostring(cell:GetAttribute("macrotext1")),
								tostring(cell.guarded), tostring(cell:GetAttribute("lb-oor")),
								cell.aura == nil and "nil" or tostring(cell.aura and true), tostring(cell.auraUnit),
								tostring(cell.auraCount ~= nil), cell:GetAlpha())
						end
					end
				end
			end
			local units = { "player" }
			if IsInRaid() then for i = 1, 40 do units[#units + 1] = "raid" .. i end
			else for i = 1, 4 do units[#units + 1] = "party" .. i end end
			for _, u in ipairs(units) do
				if UnitExists(u) then
					local parts = {}
					for i = 1, secret and 0 or 40 do
						local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, u, i, "HARMFUL")
						if not ok then parts[#parts + 1] = "err " .. tostring(a) break end
						if not a then break end
						parts[#parts + 1] = string.format("%s(%s,id %s)", S(a.name), S(a.dispelName), S(a.spellId))
					end
					local d = Scan(u)
					L("%s %s status %s: %d debuffs %s -> scan %s%s", u, S(Try(UnitName, u)), tostring(Status(u)), #parts,
						table.concat(parts, " "), d and (d.type .. " x" .. d.count) or "nothing", hidden[u] and " (secret)" or "")
				end
			end
			for _, l in ipairs(out) do ns.Print(l) end
			ns.db.clProbe = { time = date and date("%Y-%m-%d %H:%M:%S") or "?", lines = out }
			ns.Print("saved: /reload, then tell Claude")
		end, help = "cleanse: what the " .. TITLE .. " frame sees (for bug reports)" }
	end

	-- Init ----------------------------------------------------------------------------------
	-- The frame is anchored by its top-left corner so it grows down/right without moving.
	local function SaveTopLeft(self)
		local l, t = self:GetLeft(), self:GetTop()
		if not l or not t then return end
		ns.db.clPoint = { "TOPLEFT", "UIParent", "BOTTOMLEFT", l, t }
	end

	function M:Init()
		PickSpells()
		frame = CreateFrame("Frame", ns.addonName .. "CleanseFrame", UIParent, "BackdropTemplate")
		frame:SetSize(ROW_W, TITLE_H + 5 * (ROW_H + GAP) - GAP + INSET)
		frame:SetFrameStrata("LOW")
		frame:Hide()
		ns.UI.Box(frame, 0.85)
		box = CreateFrame("Frame", nil, frame, "BackdropTemplate") -- the grid's box (AnchorBox)
		frame:SetFrameLevel(math.max(frame:GetFrameLevel(), 2))
		box:SetFrameLevel(frame:GetFrameLevel() - 1) -- under the frame's title and the headers
		box:EnableMouse(false)
		box:Hide()
		title = ns.UI.FrameTitle(frame, true) -- the shared spot: (8, -6), INSET from the left
		title:SetPoint("RIGHT", frame, "RIGHT", -INSET, 0) -- a long title is cut at the edge, not drawn past it
		title:SetJustifyH("LEFT")
		title:SetWordWrap(false)
		ns.MakeMovable(frame, "clPoint", true)
		ns.ApplyPoint(frame, "clPoint")
		-- drags keep the TOPLEFT anchor (Core.lua), so growth (more members, bigger cells) goes down/right
		if ns.db.clPoint[1] ~= "TOPLEFT" then SaveTopLeft(frame); ns.ApplyPoint(frame, "clPoint") end

		for i = 1, MAX_ROWS do rows[i] = MakeRow(i) end

		header = MakeHeader(ns.addonName .. "CleanseHeader", "SecureGroupHeaderTemplate")
		if header then
			header:SetPoint("TOPLEFT", INSET, -TITLE_H)
			petHeader = MakeHeader(ns.addonName .. "CleansePetHeader", "SecureGroupPetHeaderTemplate")
			if petHeader then petHeader:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -CGAP) end
		end

		keyOwner = CreateFrame("Frame")
		for i = 1, #BUTTONS do
			local btn = CreateFrame("Button", KeyName(i), UIParent, "SecureActionButtonTemplate")
			btn:SetSize(1, 1)
			btn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -100, 100) -- off screen; used only through the key
			btn:RegisterForClicks(GetCVarBool and GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
			btn:SetAttribute("checkselfcast", false)
			btn:SetAttribute("checkfocuscast", false)
			keyBtns[i] = btn
		end

		local function Schedule(layout)
			if layout then needLayout = true end
			if dirty then return end
			dirty = true
			C_Timer.After(0, function()
				dirty = false
				if needLayout then needLayout = false; M:Layout() end
				M:Update()
			end)
		end

		local ev = CreateFrame("Frame")
		for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED",
			"PLAYER_REGEN_DISABLED", "SPELLS_CHANGED", "UNIT_PET" }) do
			ev:RegisterEvent(e)
		end
		ev:RegisterEvent("UNIT_AURA")
		ev:SetScript("OnEvent", function(_, event, unit)
			if event == "UNIT_AURA" then
				if not unit or not (unit == "player" or unit == "pet" or unit:match("^party%d$") or unit:match("^raid%d+$")
					or unit:match("^partypet%d$") or unit:match("^raidpet%d+$")) then return end
				Schedule(false)
				return
			elseif event == "SPELLS_CHANGED" then
				if not PickSpells() then return end
				ns.ApplyCleanseKey()
			elseif event == "PLAYER_REGEN_ENABLED" then
				if filtersPending then RefreshAuraFilters() end
				if keyPending then ns.ApplyCleanseKey() end
			elseif event == "PLAYER_REGEN_DISABLED" then
				Schedule(false)
				return
			end
			Schedule(true) -- roster, pets, zoning, combat end, spell set: sizes or options may change
		end)
		C_Timer.NewTicker(0.5, function() if frame:IsShown() then M:Update() end end) -- range changes without events
		ns.ApplyCleanseKey()
		M:Layout()
		M:Update()
	end

	-- Options ----------------------------------------------------------------------------
	-- the page goes into ns.optionPages now (its place: this call's file in the .toc), or, with
	-- page = false, is ns.CleansePage for the addon to put where it wants
	local function Page(UI)
		local p = UI.NewPage(TITLE, "Who has a debuff you can remove. Click a cell or row to cast. Layout options apply out of combat.")
		local W = UI.CONTENT_W
		local half = math.floor(W / 2)
		p:Add(UI.Section(p, p.y, "Show and layout") + 2)
		UI.DBToggle(p, 0, p.y, half, "clEnabled", "Show the " .. TITLE:lower() .. " frame")
		UI.DBToggle(p, half, p.y, half, "clPets", "Include pets")
		p:Add(26)
		UI.DBToggle(p, 0, p.y, half, "clRange", "Dim players out of range")
		UI.DBToggle(p, half, p.y, half, "clSound", "Sound when someone new needs it")
		p:Add(26)
		-- two per row and no descriptions: the page has a fixed height (no scrolling), and up to
		-- two keys and the ignore list need the room
		UI.DBToggle(p, 0, p.y, half, "clSolo", "Show when solo")
		UI.DBToggle(p, half, p.y, half, "clNames", "Names in cells (26 px and up)")
		p:Add(26)
		UI.DBToggle(p, 0, p.y, half, "clQuiet", "Only in combat or when needed")
		UI.DBToggle(p, half, p.y, half, "clBox", "Background and border")
		p:Add(28)
		p:Add(select(2, UI.Cycle(p, p.y, "Grid or list", { "Grid", "List" },
			function() return ns.db.clMode == "List" and "List" or "Grid" end,
			function(v) ns.db.clMode = v end,
			function() return ns.db.clMode == "List" and "one row per afflicted unit" or "one cell per group member, follows the roster in combat" end)) + 2)
		p:Add(select(2, UI.Slider(p, p.y, "Grid: cells per row", "clPerRow", 1, 10, 1, "")))
		p:Add(select(2, UI.Slider(p, p.y, "Grid: cell size", "clCell", 14, 40, 1, " px")))
		p:Add(select(2, UI.Slider(p, p.y, "List: rows", "clRows", 1, MAX_ROWS, 1, "")))
		p:Add(UI.Section(p, p.y, #BUTTONS > 1 and "Keys" or "Key") + 2)
		for i = 1, #BUTTONS do
			local id = ns.BestRank(BUTTONS[i].list) or BUTTONS[i].list[#BUTTONS[i].list]
			local label = (#BUTTONS > 1 and (ns.SpellName(id) or ("Spell " .. i)) or (TITLE .. " key"))
			p:Add(select(2, UI.KeyButton(p, p.y, label, KEYS[i], function() ns.ApplyCleanseKey() end, label:lower() .. " key")) - 8)
		end
		local note = UI.Font(p, 12, UI.C.dim)
		note:SetPoint("TOPLEFT", 0, p.y); note:SetPoint("RIGHT", p, "RIGHT")
		note:SetJustifyH("LEFT"); note:SetWordWrap(true)
		local how = #BUTTONS > 1
			and "Keys cast on your mouseover, else your target. Cells: click for the first, right-click for the second."
			or "Casts on the player under your mouse (a grid cell, the list, or any raid frame), else your target. Works in combat."
		p:Add(#BUTTONS > 1 and 30 or 44) -- two lines with two keys (the page is full), three with one
		p.cleanseBottom = p.y -- tests check it stays on the page
		p:SetScript("OnShow", function()
			local names = {}
			for n in pairs(ns.db.clIgnore or {}) do names[#names + 1] = n end
			table.sort(names)
			note:SetText(how .. "\nIgnored debuffs: |cffffffff" .. (#names > 0 and table.concat(names, ", ") or "none")
				.. "|r (" .. ns.cfg.slash[1] .. " ignore <name> adds or removes one)")
		end)
	end
	ns.CleansePage = Page
	if cfg.page ~= false then
		ns.optionPages = ns.optionPages or {}
		ns.optionPages[#ns.optionPages + 1] = Page
	end
end
