-- LibBound resource bar: Marius' layered bar art, filled to your rage (or another power), the
-- number on it, a glowing line at the fill's end and a glow round the bar when full. Horizontal or
-- vertical (the same art turned a quarter: the ornament ends up at the bottom, the fill grows
-- upward). Shown in combat or while there is any, or always if picked; movable and resizable
-- like the cards, with its own options page.
-- Looks: the addon's own skin gets the painted art; the Blizzard skin a plain bar with the game's
-- bar texture, the Flat skin a plain bar in flat colours (lib.BarLook in ComboBar.lua). The player
-- can pick the bar's look apart from the skin (powerLook: "skin", "painted" or "flat"; since 52).
-- The look is fixed until a reload, like the skin.
-- Nothing is drawn outside the bar (since 95): in the plain looks the line at the fill's end is
-- as thick as the fill and the fill box cuts off what would pass it, and the full glow is a
-- bright edge inside the bar. The rage colour is Marius' #BC4733 (since 95).
-- The plain bar (since 95) is 20 thick, so "100" fits on it upright, and its fill ends in a glow:
-- a bright edge with a soft bloom that fades back into the fill (bar.bloom) and a little ahead
-- into the empty part (bar.bloomAhead); both are nil in the painted look.
-- Rage the addon can't read (a secret value) still fills the bar and shows its number: the game
-- draws a secret value it is handed. Only what needs comparing (the full glow) is left out then.
--   Bound.InstallPowerBar(ns, {
--     power = 1,                       -- Enum.PowerType (1 rage, 3 energy)
--     title = "Rage bar",              -- the options page; also "Show the rage bar"
--     noun = "rage",                   -- for the texts
--     active = function() return true end, -- optional: when the bar may show at all (Bear Form)
--     overlay = true,                  -- optional: <prefix>Overlay on top (Dreambound's claws)
--     prefix = "RageBar",              -- media names: <prefix>Back, Fill, Frame, Full, Spark
--     fill = { 112, 44, 990, 84 }, canvas = { 1024, 128 }, -- the fill's box on the art's canvas
--     color = { r, g, b },             -- the fill in the Blizzard and Flat skins
--   })
-- Media: LibBound/tools/make_bar_media.py makes them from the art and prints the fill box.
-- Call it from Options.lua, where its page should go among the addon's own (ns.optionPages order).
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

local SCALE = 0.3 -- art pixels to screen units: the 1024x128 canvas draws 307x38
local IsSecret = lib.IsSecret
-- a quarter turn to the left: the art's left end at the bottom, its top edge on the left
local ROTATED = { 1, 0, 0, 0, 1, 1, 0, 1 }
local WHITE = "Interface\\Buttons\\WHITE8x8"
local PLAIN_W, PLAIN_H = 220, 20 -- the plain bar, horizontal
local PLAIN_FILL = PLAIN_H - 2 -- its fill's thickness, inside the 1px edge
local FLAT_LINE = 2 -- the Flat look's line at the fill's end
local STOCK_SPARK = 12 -- the Blizzard look's spark, along the bar
local BLOOM, BLOOM_AHEAD = 30, 8 -- the glow at the fill's end: back into the fill, ahead into the empty part
local BLOOM_COLOR = { 1, 0.82, 0.62 } -- warm light, added onto the fill
-- the casting bar's spark is see-through above and below its middle half: only that half is
-- drawn, so the spark is no thicker than the fill (upright, and turned a quarter to the left)
local SPARK_MID = { 0, 1, 0.25, 0.75 }
local SPARK_MID_ROTATED = { 1, 0.25, 0, 0.25, 1, 0.75, 0, 0.75 }
local SIDES = { { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
	{ "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }

-- a texture fading from one colour to another ({ r, g, b, a }): from the left to the right, or
-- from the bottom to the top
local function Gradient(tex, way, from, to)
	tex:SetTexture(WHITE)
	if CreateColor and pcall(tex.SetGradient, tex, way, CreateColor(unpack(from)), CreateColor(unpack(to))) then return end
	tex:SetVertexColor(to[1], to[2], to[3], math.max(from[4], to[4]) / 2) -- no gradients: an even glow
end

function lib.InstallPowerBar(ns, opts)
	opts = opts or {}
	local POWER = opts.power or 1
	local PREFIX = opts.prefix or "RageBar"
	local NOUN = opts.noun or "rage"
	local FILL = opts.fill or { 112, 44, 990, 84 }
	local CW, CH = (opts.canvas or { 1024, 128 })[1], (opts.canvas or { 1024, 128 })[2]
	local d = ns.defaults
	for k, v in pairs({ powerBar = true, powerVertical = false, powerNumber = true, powerAlways = false, powerLook = "skin" }) do
		if d[k] == nil then d[k] = v end
	end
	d.pbPoint = d.pbPoint or { "CENTER", "UIParent", "CENTER", 0, -230 }

	local M = {}
	ns.modules[#ns.modules + 1] = M
	local bar, sb, top, look
	local COLOR = opts.color or { 0.737, 0.278, 0.200 } -- rage: Marius' #BC4733
	local art = {} -- the canvas-sized textures, turned with the bar

	local function Active()
		if not opts.active then return true end
		local ok, on = pcall(opts.active)
		return ok and on and true or false
	end

	-- size, fill box, turn and the spark's anchor for one orientation
	local function Place(vertical)
		sb:ClearAllPoints()
		bar.spark:ClearAllPoints()
		if look ~= "painted" then
			if vertical then bar:SetSize(PLAIN_H, PLAIN_W) else bar:SetSize(PLAIN_W, PLAIN_H) end
			sb:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
			sb:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 1)
			-- the line at the fill's end, never thicker than the fill. Flat: a thin line, the last
			-- of the fill itself. Blizzard: the game's spark on the fill's end (the fill box cuts
			-- off what would pass the bar's end)
			local fill = sb:GetStatusBarTexture()
			sb:SetClipsChildren(true)
			-- the glow: brightest at the fill's end, fading back into the fill and, shorter and
			-- fainter, ahead into the empty part. As thick as the fill; the fill box cuts off what
			-- would pass the bar's ends (a fill shorter than the bloom, an end near full)
			local c = BLOOM_COLOR
			bar.bloom:ClearAllPoints(); bar.bloomAhead:ClearAllPoints()
			if vertical then
				bar.bloom:SetSize(PLAIN_FILL, BLOOM); bar.bloom:SetPoint("TOP", fill, "TOP")
				bar.bloomAhead:SetSize(PLAIN_FILL, BLOOM_AHEAD); bar.bloomAhead:SetPoint("BOTTOM", fill, "TOP")
			else
				bar.bloom:SetSize(BLOOM, PLAIN_FILL); bar.bloom:SetPoint("RIGHT", fill, "RIGHT")
				bar.bloomAhead:SetSize(BLOOM_AHEAD, PLAIN_FILL); bar.bloomAhead:SetPoint("LEFT", fill, "RIGHT")
			end
			local way = vertical and "VERTICAL" or "HORIZONTAL" -- from the left, or from the bottom
			Gradient(bar.bloom, way, { c[1], c[2], c[3], 0 }, { c[1], c[2], c[3], 0.55 })
			Gradient(bar.bloomAhead, way, { c[1], c[2], c[3], 0.30 }, { c[1], c[2], c[3], 0 })
			if look == "flat" then
				bar.spark:SetTexCoord(0, 1, 0, 1)
				if vertical then
					bar.spark:SetSize(PLAIN_FILL, FLAT_LINE)
					bar.spark:SetPoint("TOP", fill, "TOP")
				else
					bar.spark:SetSize(FLAT_LINE, PLAIN_FILL)
					bar.spark:SetPoint("RIGHT", fill, "RIGHT")
				end
			elseif vertical then
				bar.spark:SetTexCoord(unpack(SPARK_MID_ROTATED)) -- the upright spark lies across the fill's top
				bar.spark:SetSize(PLAIN_FILL, STOCK_SPARK)
				bar.spark:SetPoint("CENTER", fill, "TOP")
			else
				bar.spark:SetTexCoord(unpack(SPARK_MID))
				bar.spark:SetSize(STOCK_SPARK, PLAIN_FILL)
				bar.spark:SetPoint("CENTER", fill, "RIGHT")
			end
			sb:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
			sb:SetRotatesTexture(vertical)
			bar.vertical = vertical
			return
		end
		local s = SCALE
		local l, t, r, b = FILL[1] * s, FILL[2] * s, (CW - FILL[3]) * s, (CH - FILL[4]) * s
		if vertical then
			bar:SetSize(CH * s, CW * s)
			-- turned left: the art's left end (where the fill starts) is the bottom
			sb:SetPoint("TOPLEFT", bar, "TOPLEFT", t, -r)
			sb:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -b, l)
			for _, tex in ipairs(art) do tex:SetTexCoord(unpack(ROTATED)) end
			bar.spark:SetTexCoord(unpack(ROTATED))
			bar.spark:SetSize(128 * s, 64 * s)
			bar.spark:SetPoint("CENTER", sb:GetStatusBarTexture(), "TOP")
		else
			bar:SetSize(CW * s, CH * s)
			sb:SetPoint("TOPLEFT", bar, "TOPLEFT", l, -t)
			sb:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -r, b)
			for _, tex in ipairs(art) do tex:SetTexCoord(0, 1, 0, 1) end
			bar.spark:SetTexCoord(0, 1, 0, 1)
			bar.spark:SetSize(64 * s, 128 * s)
			bar.spark:SetPoint("CENTER", sb:GetStatusBarTexture(), "RIGHT")
		end
		sb:SetOrientation(vertical and "VERTICAL" or "HORIZONTAL")
		sb:SetRotatesTexture(vertical)
		bar.vertical = vertical
	end

	function M:Layout()
		if not bar then return end
		local vertical = ns.db.powerVertical and true or false
		if bar.vertical ~= vertical then Place(vertical); ns.ApplyPoint(bar, "pbPoint") end
	end

	local function Read()
		local ok, cur = pcall(UnitPower, "player", POWER)
		local ok2, mx = pcall(UnitPowerMax, "player", POWER)
		if not ok then cur = 0 end
		if not ok2 or IsSecret(mx) or type(mx) ~= "number" or mx <= 0 then mx = 100 end
		return cur, mx
	end

	local function Show(cur, mx)
		local secret = IsSecret(cur)
		if not secret and type(cur) ~= "number" then cur = 0 end
		sb:SetMinMaxValues(0, mx)
		pcall(sb.SetValue, sb, cur)
		if ns.db.powerNumber then
			-- a secret number goes to SetText as it is; never into and/or, which would test it
			if secret then bar.text:SetText(cur) else bar.text:SetText(tostring(cur)) end
			bar.text:Show()
		else
			bar.text:Hide()
		end
		local mid = secret or (cur > 0 and cur < mx)
		bar.spark:SetShown(mid)
		if bar.bloom then bar.bloom:SetShown(mid); bar.bloomAhead:SetShown(mid) end
		bar.full:SetShown(not secret and cur >= mx)
		return secret, cur
	end

	function M:Update()
		if not bar then return end
		M:Layout()
		if ns.unlocked then Show(60, 100); bar:Show() return end
		if not (ns.db.powerBar and Active()) then bar:Hide() return end
		local secret, cur = Show(Read())
		local some = not secret and cur > 0
		if some or ns.InCombat() or ns.db.powerAlways then bar:Show() else bar:Hide() end
	end

	-- the painted bar: Marius' layers, the frame over the fill
	local function BuildPainted()
		local media = ns.MEDIA .. PREFIX
		local back = bar:CreateTexture(nil, "BACKGROUND")
		back:SetTexture(media .. "Back"); back:SetAllPoints()
		art[#art + 1] = back
		sb:SetStatusBarTexture(media .. "Fill")
		bar.spark:SetTexture(media .. "Spark")
		local frame = top:CreateTexture(nil, "ARTWORK")
		frame:SetTexture(media .. "Frame"); frame:SetAllPoints()
		art[#art + 1] = frame
		if opts.overlay then
			local o = top:CreateTexture(nil, "OVERLAY")
			o:SetTexture(media .. "Overlay"); o:SetAllPoints()
			art[#art + 1] = o
			bar.overlay = o
		end
		bar.full:SetTexture(media .. "Full"); bar.full:SetAllPoints()
		art[#art + 1] = bar.full
		bar.text:SetFont(lib.FONTS.friz, 11, "OUTLINE")
	end

	-- the plain bar (Blizzard and Flat skins): a dark track, a 1px edge, the fill in the power's
	-- colour; full is a bright edge, inside the bar
	local function BuildPlain()
		local back = bar:CreateTexture(nil, "BACKGROUND")
		back:SetAllPoints(); back:SetColorTexture(0, 0, 0, look == "flat" and 0.75 or 0.55)
		sb:SetStatusBarTexture(look == "flat" and WHITE or lib.STOCK_TEX.statusbar)
		sb:SetStatusBarColor(COLOR[1], COLOR[2], COLOR[3], 1)
		if look == "flat" then
			bar.spark:SetTexture(WHITE); bar.spark:SetVertexColor(1, 0.95, 0.85, 0.85)
		else
			bar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
		end
		-- the glow at the fill's end, under the line (Place sizes and turns it)
		bar.bloom = sb:CreateTexture(nil, "ARTWORK", nil, 1)
		bar.bloomAhead = sb:CreateTexture(nil, "ARTWORK", nil, 1)
		bar.bloom:SetBlendMode("ADD"); bar.bloomAhead:SetBlendMode("ADD")
		local edge = look == "flat" and { 0, 0, 0, 1 } or { 0.55, 0.55, 0.55, 1 }
		for _, side in ipairs(SIDES) do
			local e = top:CreateTexture(nil, "ARTWORK")
			e:SetColorTexture(edge[1], edge[2], edge[3], edge[4])
			e:SetPoint(side[1]); e:SetPoint(side[2])
			if side[3] then e:SetHeight(1) else e:SetWidth(1) end
		end
		-- full: the edge lights up in the fill's colour, made lighter. 2px, over the 1px edge and
		-- the fill's rim, so it stays inside the bar (until 95 it was a glow 2px round the bar)
		bar.full:Hide()
		local lit = CreateFrame("Frame", nil, top)
		lit:SetAllPoints()
		local r, g, b = (COLOR[1] + 1) / 2, (COLOR[2] + 1) / 2, (COLOR[3] + 1) / 2
		for _, side in ipairs(SIDES) do
			local e = lit:CreateTexture(nil, "OVERLAY")
			e:SetColorTexture(r, g, b, 1)
			e:SetPoint(side[1]); e:SetPoint(side[2])
			if side[3] then e:SetHeight(2) else e:SetWidth(2) end
		end
		bar.full = lit
		bar.text:SetFont(look == "flat" and lib.FONTS.arialn or lib.FONTS.friz, 11, "OUTLINE")
	end

	-- the bar's own pick wins over the skin's
	local function Look()
		local pick = ns.db.powerLook
		if pick == "painted" or pick == "flat" then return pick end
		return lib.BarLook(ns)
	end

	function M:Init()
		look = Look()
		bar = CreateFrame("Frame", ns.addonName .. "PowerBar", UIParent)
		bar:SetFrameStrata("MEDIUM")
		bar.look = look
		sb = CreateFrame("StatusBar", nil, bar)
		sb:SetFrameLevel(bar:GetFrameLevel() + 1)
		bar.status = sb
		bar.spark = sb:CreateTexture(nil, "OVERLAY")
		bar.spark:SetBlendMode("ADD")
		-- the frame (and claws, the full glow, the number) over the fill
		top = CreateFrame("Frame", nil, bar)
		top:SetAllPoints(); top:SetFrameLevel(bar:GetFrameLevel() + 3)
		bar.full = top:CreateTexture(nil, "OVERLAY")
		bar.full:SetBlendMode("ADD")
		bar.text = top:CreateFontString(nil, "OVERLAY")
		bar.text:SetPoint("CENTER", sb, "CENTER")
		bar.text:SetTextColor(1, 0.93, 0.80)
		if look == "painted" then BuildPainted() else BuildPlain() end
		Place(ns.db.powerVertical and true or false)
		ns.MakeMovable(bar, "pbPoint", true)
		ns.ApplyPoint(bar, "pbPoint")
		bar:EnableMouse(false)
		bar:Hide()
		local f = CreateFrame("Frame")
		f:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
		f:RegisterUnitEvent("UNIT_MAXPOWER", "player")
		f:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
		for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD",
			"UPDATE_SHAPESHIFT_FORM" }) do f:RegisterEvent(e) end
		f:SetScript("OnEvent", function() M:Update() end)
		M:Update()
	end

	ns.optionPages[#ns.optionPages + 1] = function(UI)
		local title = opts.title or "Rage bar"
		local p = UI.NewPage(title, opts.about or ("Your " .. NOUN .. " in a bar of its own."))
		local W = UI.CONTENT_W
		p:Add(select(2, UI.DBToggle(p, 0, p.y, W, "powerBar", "Show the " .. title:lower(), "While you have " .. NOUN .. " or are in combat.")) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, W, "powerVertical", "Vertical", "Upright, filling from the bottom.")) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, W, "powerNumber", "Show the number")) + 6)
		p:Add(select(2, UI.DBToggle(p, 0, p.y, W, "powerAlways", "Always show the bar", "Also out of combat with no " .. NOUN .. ".")) + 8)
		-- the look: as the skin, or painted / flat whatever the skin (applies after a reload)
		local LOOKS = { { "skin", "As the skin" }, { "painted", "Painted" }, { "flat", "Flat" } }
		local names, keyOf, nameOf = {}, {}, {}
		for _, l in ipairs(LOOKS) do names[#names + 1] = l[2]; keyOf[l[2]] = l[1]; nameOf[l[1]] = l[2] end
		local about = {
			skin = "Painted in the addon's own skin; plain in Blizzard and Flat.",
			painted = "The painted bar, whatever the skin.",
			flat = "A plain bar in flat colours, whatever the skin.",
		}
		local function Current() return nameOf[ns.db.powerLook] and ns.db.powerLook or "skin" end
		p:Add(select(2, UI.Cycle(p, p.y, "Look", names,
			function() return nameOf[Current()] end,
			function(n) ns.db.powerLook = keyOf[n]; p.lookRow.Sync() end,
			function() return about[Current()] end)) + 4)
		local pending = UI.Font(p, 12, UI.C.accent)
		local reload = UI.Button(p, "Reload now", 120, 24)
		reload:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, p.y)
		reload:SetScript("OnClick", function() ReloadUI() end)
		pending:SetPoint("TOPLEFT", 0, p.y - 5); pending:SetPoint("RIGHT", reload, "LEFT", -10, 0)
		p.lookRow = UI.Syncer(function()
			local changed = look ~= nil and Look() ~= look
			pending:SetText(changed and "Reload to switch the bar's look." or "")
			reload:SetShown(changed)
		end)
		p:Add(30)
		p:Add(UI.Note(p, p.y, "Unlock frames to move the bar or scroll on it to resize it."))
	end
end
