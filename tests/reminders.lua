-- tests/reminders.lua: "Show when" (Reminders.lua, LibBound 98) for wowbench scenarios. Synced into
-- Libs/LibBound/tests/ by tools/sync-libbound.sh.
--   local R = dofile(wb.dir .. "/Libs/LibBound/tests/reminders.lua")
--   R.Card(ns, "thorns", "DreamboundThornsFrame", { spell = "Thorns", key = "DreamboundBuffKey" })
--     a card that is up now (the buff missing), under each choice alone, in a party and in a raid;
--     with spell and key: also what the buff key holds, out of combat (press) and for a fight.
--     opts.press / opts.fight = false: leave that one out. opts.setting: another key than <key>When
--   R.Rows(ns, { "Mark of the Wild", ... })  the rows of the Reminders page, in order
--   R.Sliders(ns, { "Mark of the Wild", ... })  the warning time sliders, and the page they are on
local R = {}
local wb = _G.wb
local PARTY = { { name = "Garrosh", classFile = "WARRIOR" }, { name = "Thrall", classFile = "SHAMAN" } }
R.PARTY = PARTY

function R.Go(place)
	wb.leave()
	if place ~= "alone" then wb.join(PARTY, place == "raid") end
	wb.advance(1.1)
end

local SHOWS = {
	always = { alone = true, party = true, raid = true },
	group = { alone = false, party = true, raid = true },
	noraid = { alone = true, party = true, raid = false },
}
function R.Card(ns, key, frame, opts)
	opts = opts or {}
	local setting = opts.setting or key .. "When"
	wb.expect(key .. ": Always by default", ns.db[setting], "always")
	for _, when in ipairs({ "always", "group", "noraid" }) do
		ns.db[setting] = when
		for _, place in ipairs({ "alone", "party", "raid" }) do
			R.Go(place)
			local want = SHOWS[when][place]
			local at = key .. " " .. when .. ", " .. place .. ": "
			wb.expect(at .. "the card", wb.shown(frame), want)
			if opts.key then
				local btn = wb.frame(opts.key)
				local function Has(attr) return (btn:GetAttribute(attr) or ""):find(opts.spell, 1, true) ~= nil end
				if opts.press ~= false then wb.expect(at .. "a press casts it", Has("macrotext"), want) end
				if opts.fight ~= false then wb.expect(at .. "in a fight too", Has("combatmacro"), want) end
			end
		end
	end
	-- an answer the game hides counts as yes, whatever the choice
	local group, raid = wb.G.IsInGroup, wb.G.IsInRaid
	rawset(wb.G, "IsInGroup", function() return wb.SECRET end)
	rawset(wb.G, "IsInRaid", function() return wb.SECRET end)
	for _, when in ipairs({ "group", "noraid" }) do
		ns.db[setting] = when
		wb.expect(key .. " " .. when .. ": a hidden answer shows it", ns.ShowWhen(setting:gsub("When$", "")), true)
	end
	rawset(wb.G, "IsInGroup", group); rawset(wb.G, "IsInRaid", raid)
	ns.db[setting] = "always"
	R.Go("alone")
end

local function Page(ns, title)
	if not (ns.optionsState.win and ns.optionsState.win:IsShown()) then ns.ToggleOptions() end
	for i, p in ipairs(ns.optionsState.pages) do
		if p.title == title then ns.optionsState.Select(i); return p.frame end
	end
end

function R.Rows(ns, want)
	local page, got = Page(ns, "Reminders"), {}
	for _, c in ipairs(ns.optionsState.controls) do
		if c.values and c:GetParent() == page then got[#got + 1] = c.labelText end
	end
	wb.expect("the Reminders page's rows", table.concat(got, ", "), table.concat(want, ", "))
	-- a click on a choice is saved, and the row shows it
	for _, c in ipairs(ns.optionsState.controls) do
		if c.values and c:GetParent() == page and c.labelText == want[1] then
			local pick = c.values[#c.values]
			c:GetScript("OnMouseWheel")(c, 1) -- up from the first: round to the last
			wb.expect(want[1] .. ": the wheel picks the last choice", c.GetValueText(), pick)
			c:GetScript("OnMouseWheel")(c, -1)
			wb.expect("and back to the first", c.GetValueText(), c.values[1])
		end
	end
end

function R.Sliders(ns, want, title)
	local page, got = Page(ns, title or "Reminders"), {}
	wb.check(page, "the page " .. (title or "Reminders"))
	for _, r in ipairs(page.__regions or {}) do
		local name = (r.__text or ""):match("^(.-)  |c.*0%.5%-[%d%.]+ min")
		if name then got[#got + 1] = name end
	end
	wb.expect("warning time sliders", table.concat(got, ", "), table.concat(want, ", "))
end

return R
