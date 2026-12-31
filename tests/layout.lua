-- tests/layout.lua: where things sit and how wide text is, for wowbench scenarios (LibBound 93).
-- The stand-in client records every SetPoint, size and text but has no layout engine (GetBottom
-- and GetRight are fixed numbers, a string is 6 px a letter and 12 px high). This works the rects
-- out from the recorded anchors, and teaches the stub's font strings an estimated size: a width per
-- letter in em (narrow, normal, capital, wide), wrapping at their width unless SetWordWrap(false). Estimates, not the
-- game's font metrics: a check that passes here can still be a pixel or two off in game; Options.lua
-- measures the real thing in a dev copy. Synced into Libs/LibBound/tests/ by tools/sync-libbound.sh.
--   local L = dofile(wb.dir .. "/Libs/LibBound/tests/layout.lua")
--   L.Problems(root, opts) -> list of strings (empty: fits); L.Rect(region, root) -> l, r, t, b
--   L.Outside(root) -> list of strings: textures and frames drawn outside root's box (95)
--   L.Pages(ns) -> { { title, used, height, problems } }, every options page shown once and measured
--   L.Window(ns) -> list of strings: the options window around the pages: sidebar, header, footer (100)
--   L.CheckPages(ns): all of that as checks, in every skin; first it makes sure the measuring itself
--     still finds a page that is too tall and a text that is too long (100)
local L = {}
local wb = _G.wb -- the stand-in client's test API

-- the stub's Frame table: methods every widget shares (an upvalue of each widget's __index)
local Frame
do
	local probe = wb.G.CreateFrame("Frame")
	local index = getmetatable(probe).__index
	for i = 1, 20 do
		local n, v = debug.getupvalue(index, i)
		if not n then break end
		if n == "Frame" then Frame = v end
	end
	assert(Frame, "layout.lua: the stub's Frame table was not found")
end

-- font size: SetFont's, else the font object's (by name), else 12
local OBJ = { Small = 10, Large = 16, Huge = 20, Med = 13 }
local function FontSize(fs)
	if fs.__fontSize then return fs.__fontSize end
	local o = fs.__fontObject or fs.__template
	local name = type(o) == "string" and o or (type(o) == "table" and o.__name) or ""
	for k, v in pairs(OBJ) do if name:find(k) then return v end end
	return 12
end
L.FontSize = FontSize

-- the text as drawn: colour codes go, a |T texture| is a square of the line's height
local function Plain(text, size)
	text = tostring(text or "")
	local icons = 0
	text = text:gsub("|T.-|t", function() icons = icons + 1 return "" end)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return text, icons * size
end
local function Lines(fs)
	local n = 0
	for _ in (tostring(fs.__text or "") .. "\n"):gmatch("(.-)\n") do n = n + 1 end
	return n
end
-- a letter's width in em, roughly as the game's default font (Friz Quadrata) draws it
local function Em(c)
	if c:find("[ijl%.,:;'!|%(%)%[%] ]") then return 0.28 end
	if c:find("[frtI]") then return 0.38 end
	if c:find("[mwMW]") then return 0.85 end
	if c:find("%u") then return 0.66 end
	return 0.54
end
local function NaturalWidth(fs)
	local size = FontSize(fs)
	local widest = 0
	for line in (tostring(fs.__text or "") .. "\n"):gmatch("(.-)\n") do
		local text, extra = Plain(line, size)
		local em = 0
		for c in text:gmatch(".") do em = em + Em(c) end
		widest = math.max(widest, em * size + extra)
	end
	return math.ceil(widest)
end
L.NaturalWidth = NaturalWidth
local function LineHeight(fs) return math.ceil(FontSize(fs) * 1.15) end

local origCreate = Frame.CreateFontString
function Frame:CreateFontString(name, layer, template)
	local fs = origCreate(self, name, layer, template)
	if type(template) == "string" then fs.__template = template end
	return fs
end
function Frame:SetWordWrap(on) self.__wrap = on and true or false end
function Frame:GetWordWrap() return self.__wrap ~= false end
function Frame:CanWordWrap() return self.__wrap ~= false end
function Frame:GetStringWidth() return NaturalWidth(self) end
function Frame:GetUnboundedStringWidth() return NaturalWidth(self) end
-- wrapped at the width it was given (SetWidth): a long description makes its row taller, as in game
function Frame:GetStringHeight()
	local lh = LineHeight(self)
	if (self.__text or "") == "" then return 0 end
	local w, nat = self.__w or 0, NaturalWidth(self)
	if self.__wrap == false or w <= 0 or nat <= w + 1 then return lh * Lines(self) end
	return lh * math.max(Lines(self), math.ceil(nat * 1.08 / w)) -- words break early: a little extra
end
function Frame:GetNumLines()
	return math.max(1, math.floor(self:GetStringHeight() / LineHeight(self) + 0.5))
end
-- scroll frames (a page with a scrolled list calls these on show)
function Frame:GetVerticalScroll() return self.__vscroll or 0 end
function Frame:SetVerticalScroll(v) self.__vscroll = v end
function Frame:GetVerticalScrollRange() return 0 end
function Frame:SetScrollChild(c) self.__scrollChild = c; c.__scrollOf = self end -- since 100: the resolver places it
-- a frame that cuts its children off at its own box (the power bar's fill, since 95)
function Frame:SetClipsChildren(on) self.__clips = on and true or false end
function Frame:DoesClipChildren() return self.__clips == true end
function Frame:IsTruncated()return self.__wrap == false and (self.__w or 0) > 0 and NaturalWidth(self) > self.__w end

-- a point name split in its horizontal and vertical part
local H = { TOPLEFT = "L", LEFT = "L", BOTTOMLEFT = "L", TOPRIGHT = "R", RIGHT = "R", BOTTOMRIGHT = "R", TOP = "C", CENTER = "C", BOTTOM = "C" }
local V = { TOPLEFT = "T", TOP = "T", TOPRIGHT = "T", BOTTOMLEFT = "B", BOTTOM = "B", BOTTOMRIGHT = "B", LEFT = "C", CENTER = "C", RIGHT = "C" }

-- rects relative to `root` (its top left at 0, 0; y goes up, so a rect below is negative):
-- l, r, t, b, or nil when it hangs on something outside root's tree
local function Resolver(root)
	local cache, busy = {}, {}
	local function Rect(o)
		if o == root then return { 0, root.__w or 0, 0, -(root.__h or 0) } end
		if cache[o] ~= nil then return cache[o] or nil end
		if busy[o] then return nil end
		busy[o] = true
		local pts = rawget(o, "__points") or {}
		local l, r, t, b, cx, cy
		for _, p in ipairs(pts) do
			local rel = p[2]
			if rel == nil then rel = o.__parent end
			if type(rel) == "string" then rel = wb.G[rel] end
			local rr = rel and Rect(rel)
			if not rr then busy[o] = nil; cache[o] = false; return nil end
			local rp = p[3] or p[1]
			local ax = (H[rp] == "L" and rr[1]) or (H[rp] == "R" and rr[2]) or (rr[1] + rr[2]) / 2
			local ay = (V[rp] == "T" and rr[3]) or (V[rp] == "B" and rr[4]) or (rr[3] + rr[4]) / 2
			ax, ay = ax + (p[4] or 0), ay + (p[5] or 0)
			local h, v = H[p[1]], V[p[1]]
			if h == "L" then l = ax elseif h == "R" then r = ax else cx = ax end
			if v == "T" then t = ay elseif v == "B" then b = ay else cy = ay end
		end
		if o.__scrollOf then -- a scrolled list: at the top left of its scroll frame
			local s = Rect(o.__scrollOf)
			if s then l, t, r, b = s[1], s[3], s[1] + (o.__w or 0), s[3] - (o.__h or 0) end
		end
		if #pts == 0 and not l then busy[o] = nil; cache[o] = false; return nil end
		local isText = o.__kind == "FontString"
		local w = o.__w or 0
		if not (l and r) then
			if w <= 0 and isText then w = NaturalWidth(o) end
			if l then r = l + w elseif r then l = r - w else l, r = (cx or 0) - w / 2, (cx or 0) + w / 2 end
		end
		local h = o.__h or 0
		if not (t and b) then
			if h <= 0 and isText then
				local saved = o.__w
				o.__w = r - l
				h = (o.__text or "") == "" and 0 or o:GetStringHeight()
				o.__w = saved
			end
			if t then b = t - h elseif b then t = b + h else t, b = (cy or 0) + h / 2, (cy or 0) - h / 2 end
		end
		local out = { l, r, t, b }
		busy[o] = nil
		cache[o] = out
		return out
	end
	return Rect
end

function L.Rect(o, root)
	local r = Resolver(root)(o)
	if r then return r[1], r[2], r[3], r[4] end
end

local function Shown(o, root)
	while o and o ~= root do
		if o.__shown == false then return false end
		o = o.__parent
	end
	return true
end

-- every shown region and frame under root
local function Walk(root)
	local out = {}
	local function Go(f)
		for _, r in ipairs(f.__regions or {}) do if r.__shown ~= false then out[#out + 1] = r end end
		for _, c in ipairs(f.__children or {}) do
			if c.__shown ~= false then out[#out + 1] = c; Go(c) end
		end
	end
	Go(root)
	return out
end
L.Walk = Walk

local function Name(o)
	if o.__kind == "FontString" then return ("text %q"):format(tostring(o.__text or "")) end
	return (o.__name or o.__kind or "?")
end
L.Name = Name

local function Overlap(a, b)
	local w = math.min(a[2], b[2]) - math.max(a[1], b[1])
	local h = math.min(a[3], b[3]) - math.max(a[4], b[4])
	return w > 1 and h > 1
end
L.Overlap = Overlap

-- what a player clicks or types in
local CONTROL = { Button = true, CheckButton = true, Slider = true, EditBox = true }
local function Inside(o, frame)
	while o do if o == frame then return true end o = o.__parent end
	return false
end
-- a control by its name or its first text
local function Label(o)
	for _, r in ipairs(o.__regions or {}) do
		if r.__kind == "FontString" and (r.__text or "") ~= "" then return ("%s %q"):format(o.__kind, tostring(r.__text)) end
	end
	return Name(o)
end

-- Problems(root, opts): everything shown under root must sit inside it (opts.slack px); no two
-- shown texts may overlap; a text with a width of its own (two anchors or SetWidth) must fit it,
-- unless it truncates on purpose (opts.truncates[fs]); opts.frames: frames that must not overlap
-- one another (rows, blocks)
function L.Problems(root, opts)
	opts = opts or {}
	local edge = opts.slack or 1
	local full = Resolver(root)
	local W, Hh = root.__w or 0, root.__h or 0
	local out = {}
	local texts = {}
	-- what is in a scrolled list shows only inside it (nil: scrolled out of sight)
	local function Rect(o)
		local r = full(o)
		local p = o.__parent
		while r and p and p ~= root do
			local s = p.__kind == "ScrollFrame" and full(p)
			if s then
				r = { r[1], r[2], math.min(r[3], s[3]), math.max(r[4], s[4]) }
				if r[3] <= r[4] then return nil, true end
			end
			p = p.__parent
		end
		return r
	end
	for _, o in ipairs(Walk(root)) do
		local r, away = Rect(o)
		local empty = o.__kind == "FontString" and (o.__text or "") == ""
		if not r and not away and not empty and o.__kind == "FontString" and not (opts.skip and opts.skip[o]) then
			out[#out + 1] = ("%s has no place that can be worked out"):format(Name(o)) -- since 100: not silently passed
		end
		if r and not empty and not (opts.skip and opts.skip[o]) then
			-- art (a checkbox's texture) carries see-through padding: a few px over the edge is fine
			local slack = o.__kind == "Texture" and math.max(edge, 5) or edge
			if r[2] - W > slack then out[#out + 1] = ("%s runs %d px past the right edge"):format(Name(o), math.floor(r[2] - W + 0.5)) end
			if r[1] < -slack then out[#out + 1] = ("%s starts %d px left of the box"):format(Name(o), math.floor(-r[1] + 0.5)) end
			if -r[4] - Hh > slack then out[#out + 1] = ("%s runs %d px past the bottom"):format(Name(o), math.floor(-r[4] - Hh + 0.5)) end
			if r[3] > slack then out[#out + 1] = ("%s sticks %d px out at the top"):format(Name(o), math.floor(r[3] + 0.5)) end
			if o.__kind == "FontString" then
				texts[#texts + 1] = { o = o, r = r }
				local boxW = r[2] - r[1]
				local own = (o.__w or 0) > 0 or #(rawget(o, "__points") or {}) >= 2
				if own and NaturalWidth(o) > boxW + 1 and not (opts.truncates and opts.truncates[o]) then
					if o.__wrap == false then
						out[#out + 1] = ("%s is cut: %d px of text in %d px"):format(Name(o), NaturalWidth(o), math.floor(boxW))
					elseif (o.__h or 0) > 0 and o:GetStringHeight() > o.__h + 1 then
						out[#out + 1] = ("%s wraps past its height"):format(Name(o))
					end
				end
			end
		end
	end
	-- since 100: a text on top of a control it isn't part of, and a text that spills out of its button
	local controls = {}
	for _, o in ipairs(Walk(root)) do
		if CONTROL[o.__kind] and not (opts.skip and opts.skip[o]) then
			local r = Rect(o)
			-- a button that draws nothing is a click area over a text (a slider's typed value): meant to
			if r and r[2] - r[1] > 0 and r[3] - r[4] > 0 and not (o.__kind == "Button" and #o.__regions + #o.__children == 0) then controls[#controls + 1] = { o = o, r = r } end
		end
	end
	for _, t in ipairs(texts) do
		for _, c in ipairs(controls) do
			if not Inside(t.o, c.o) and Overlap(t.r, c.r) then
				out[#out + 1] = ("%s lies on %s"):format(Name(t.o), Label(c.o))
			elseif t.o.__parent == c.o and c.o.__kind == "Button" and not (opts.truncates and opts.truncates[t.o]) then
				local over = math.max(c.r[1] - t.r[1], t.r[2] - c.r[2], t.r[3] - c.r[3], c.r[4] - t.r[4])
				if over > 2 then out[#out + 1] = ("%s runs %d px out of its button"):format(Name(t.o), math.floor(over + 0.5)) end
			end
		end
	end
	for i = 1, #texts do
		for j = i + 1, #texts do
			if Overlap(texts[i].r, texts[j].r) then
				out[#out + 1] = ("%s and %s overlap"):format(Name(texts[i].o), Name(texts[j].o))
			end
		end
	end
	local frames = opts.frames or {}
	for i = 1, #frames do
		for j = i + 1, #frames do
			local a, b = Rect(frames[i]), Rect(frames[j])
			if a and b and Shown(frames[i], root) and Shown(frames[j], root) and Overlap(a, b) then
				out[#out + 1] = ("%s and %s overlap"):format(Name(frames[i]), Name(frames[j]))
			end
		end
	end
	return out
end

-- Outside(root): every shown texture and frame under root that is drawn outside root's box, as
-- a list of strings (empty: all inside). Exact, no slack. What a clipping frame
-- (SetClipsChildren) cuts off is not drawn, so it does not count. Texts are not measured
-- (Problems does that, with its estimates). Since 95.
function L.Outside(root)
	local Rect = Resolver(root)
	local W, Hh = root.__w or 0, root.__h or 0
	local out = {}
	for _, o in ipairs(Walk(root)) do
		local r = o.__kind ~= "FontString" and Rect(o)
		if r then
			local l, rr, t, b = r[1], r[2], r[3], r[4]
			local p = o.__parent
			while p do -- root too: a root that clips shows nothing outside itself
				local c = p.__clips and Rect(p)
				if c then l, rr, t, b = math.max(l, c[1]), math.min(rr, c[2]), math.min(t, c[3]), math.max(b, c[4]) end
				if p == root then break end
				p = p.__parent
			end
			if rr > l and t > b and (l < -0.01 or rr > W + 0.01 or t > 0.01 or b < -Hh - 0.01) then
				out[#out + 1] = ("%s at %.1f..%.1f across, %.1f..%.1f down in a box of %.1f x %.1f"):format(Name(o), l, rr, -t, -b, W, Hh)
			end
		end
	end
	return out
end

-- the lowest point anything shown on root reaches, in px from its top
function L.Used(root)
	local Rect = Resolver(root)
	local low = 0
	for _, o in ipairs(Walk(root)) do
		local r = Rect(o)
		local empty = o.__kind == "FontString" and (o.__text or "") == ""
		if r and not empty then low = math.max(low, -r[4]) end
	end
	return math.ceil(low)
end

-- the options window: each page shown in turn and measured. The page's controls (its direct child
-- frames: rows, sliders, buttons) must not overlap one another either
function L.Pages(ns)
	local opt = ns.optionsState
	if not (opt and opt.win and opt.win:IsShown()) then ns.ToggleOptions() end
	local out = {}
	for i, pg in ipairs(opt.pages) do
		opt.Select(i)
		local p = pg.frame
		p:Hide(); p:Show() -- pages that lay out on show (the DoTs page)
		local frames = {}
		for _, c in ipairs(p.__children or {}) do
			if c.__shown ~= false and c.__kind ~= "EditBox" then frames[#frames + 1] = c end
		end
		local probs = L.Problems(p, { frames = frames })
		-- a switch's label (the first text of its row) stays on one line: a description may wrap
		for _, c in ipairs(frames) do
			if c.__kind == "Button" then
				for _, r in ipairs(c.__regions or {}) do
					if r.__kind == "FontString" then
						local l, rr = L.Rect(r, p)
						if l and (r.__text or "") ~= "" and NaturalWidth(r) > rr - l + 1 then
							probs[#probs + 1] = ("label %q doesn't fit its row: %d px of text in %d"):format(tostring(r.__text), NaturalWidth(r), math.floor(rr - l))
						end
						break
					end
				end
			end
		end
		out[#out + 1] = { title = pg.title, used = L.Used(p), height = p.__h, problems = probs }
	end
	return out
end

-- the options window itself: its parts (header, sidebar, footer, the page) apart, and the texts and
-- buttons of the sidebar and the footer inside them and off one another
function L.Window(ns)
	local opt = ns.optionsState
	if not (opt and opt.win and opt.win:IsShown()) then ns.ToggleOptions() end
	local win = opt.win
	local parts, out = {}, {}
	local page = {}
	for _, pg in ipairs(opt.pages) do page[pg.frame] = true end
	local Rect = Resolver(win)
	for _, c in ipairs(win.__children) do
		local r = c.__shown ~= false and Rect(c)
		-- a bar or a page: the close button lies on one on purpose, and the skin's border and art
		-- cover the whole window
		if r and r[2] - r[1] > 100 and r[3] - r[4] > 30 and r[3] - r[4] < win.__h - 20 then parts[#parts + 1] = c end
	end
	for i, a in ipairs(parts) do
		for j = i + 1, #parts do
			if Overlap(Rect(a), Rect(parts[j])) then out[#out + 1] = ("window part %d and %d overlap"):format(i, j) end
		end
		if not page[a] then
			-- its size comes from its anchors: give it to Problems, which reads width and height
			local r, w, h = Rect(a), a.__w, a.__h
			a.__w, a.__h = r[2] - r[1], r[3] - r[4]
			local buttons = {}
			for _, c in ipairs(a.__children) do if CONTROL[c.__kind] and c.__shown ~= false then buttons[#buttons + 1] = c end end
			for _, p in ipairs(L.Problems(a, { frames = buttons })) do out[#out + 1] = p end
			a.__w, a.__h = w, h
		end
	end
	return out, #parts
end

-- the measuring finds what it is for: planted faults on a page of its own
function L.SelfTest()
	local function Page()
		local p = wb.G.CreateFrame("Frame")
		p:SetSize(538, 494)
		return p
	end
	local function Text(parent, text, x, y, w)
		local fs = parent:CreateFontString()
		fs:SetFont("Fonts\\FRIZQT__.TTF", 12, ""); fs:SetPoint("TOPLEFT", x, y); fs:SetText(text)
		if w then fs:SetWidth(w); fs:SetWordWrap(false) end
		return fs
	end
	local function Finds(what, p, words)
		local all = table.concat(L.Problems(p), "; ")
		wb.check(all:find(words, 1, true), ("the layout check finds %s (%s)"):format(what, all))
	end
	local p = Page(); Text(p, "fits", 0, -10)
	wb.expect("a page that fits has no problems", #L.Problems(p), 0)
	p = Page(); local b = wb.G.CreateFrame("Button", nil, p); b:SetSize(100, 26); b:SetPoint("TOPLEFT", 0, -480)
	Finds("a page taller than its window", p, "past the bottom")
	p = Page(); Text(p, ("long words "):rep(20), 0, -10)
	Finds("a text past the right edge", p, "past the right edge")
	p = Page(); Text(p, "a label longer than its box", 0, -10, 40)
	Finds("a text cut by its box", p, "is cut")
	p = Page(); Text(p, "a note over a button", 0, -10)
	b = wb.G.CreateFrame("Button", nil, p); b:SetSize(100, 26); b:SetPoint("TOPLEFT", 40, -10); b:CreateTexture():SetAllPoints()
	Finds("a text on a control", p, "lies on")
	p = Page(); b = wb.G.CreateFrame("Button", nil, p); b:SetSize(40, 26); b:SetPoint("TOPLEFT", 40, -10)
	Text(b, "wider than the button", 0, -5)
	Finds("a text spilling out of its button", p, "out of its button")
end

-- for a scenario: one check per page, the heights in the log
-- settings whose value changes a line of text on a page (a choice's note): each value is measured
local VARIANTS = {
	{ key = "skin", values = function(ns) return ns.UI and ns.UI.SkinOrder end },
	{ key = "powerLook", values = function() return { "skin", "painted", "flat" } end },
}
function L.CheckPages(ns)
	local heights = {}
	L.SelfTest()
	local around, parts = L.Window(ns)
	wb.check(parts >= 3, "the window's header, sidebar and footer were measured")
	wb.check(#around == 0, "the options window's sidebar, header and footer fit" .. (#around > 0 and (": " .. table.concat(around, "; ")) or ""))
	for _, pg in ipairs(L.Pages(ns)) do
		heights[#heights + 1] = ("%s %d"):format(pg.title, pg.used)
		wb.check(#pg.problems == 0, ("page %s fits (%d of %d px)%s"):format(pg.title, pg.used, pg.height,
			#pg.problems > 0 and (": " .. table.concat(pg.problems, "; ")) or ""))
	end
	local opt = ns.optionsState
	for _, v in ipairs(VARIANTS) do
		local values = v.values(ns)
		if values and ns.db[v.key] ~= nil or (values and v.key == "skin") then
			local was = ns.db[v.key]
			for _, value in ipairs(values) do
				ns.db[v.key] = value
				for _, c in ipairs(opt.controls) do if c.Sync then pcall(c.Sync, c) end end
				for _, pg in ipairs(L.Pages(ns)) do
					wb.check(#pg.problems == 0, ("page %s with %s = %s fits%s"):format(pg.title, v.key, tostring(value),
						#pg.problems > 0 and (": " .. table.concat(pg.problems, "; ")) or ""))
				end
			end
			ns.db[v.key] = was
			for _, c in ipairs(opt.controls) do if c.Sync then pcall(c.Sync, c) end end
		end
	end
	wb.say("page heights (px of 494): " .. table.concat(heights, ", "))
	return heights
end

return L
