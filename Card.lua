-- LibBound cards: the one look for reminders (a buff that is missing or running out, water to
-- conjure...). The spell icon on a dark panel with a double rule, dressed by the skin:
--   burst   = "Sunburst"  a light behind the icon that turns slowly and breathes (Lightbound)
--   ring    = "Ring"      a ring around a round icon;  round = true masks the icon round
--   studs   = "Stud"      ornaments in the corners
--   frost   = "Frost"     a frosted-glass layer over the panel (Chronobound)
--   shards  = "Shard"     crystal shards cut into the corners
--   crest   = "Crest"     a large faint class motif behind the right side, cut off by the edge
--                         (crestTint = { r, g, b, a }); also in the options window and travel panel
--   breathe = true        the edge itself breathes while the card glows
-- Texture names are files in the addon's Media folder. Quiet on purpose: no flicker, no swelling.
-- card:SetIcon(tex), SetTitle(text), SetStatus(text, urgent), SetFaded(on), Glow(on), SetExplain(text)
-- Two looks (since 63): ACTION (something to do now: the edge in the skin's glowEdge, the title
-- lifted toward white, the panel at full strength) and INFO (a running timer, nothing to do yet: a
-- dimmer edge and rules, a dimmer title and status, the panel a little more see-through). By
-- default a card is ACTION while it glows or its status is urgent (SetStatus(text, true)), INFO
-- otherwise. card:SetUrgent(true|false) fixes the look from code (the buff timers: countdown = INFO,
-- "has run out" = ACTION); SetUrgent(nil) goes back to the default. card.IsUrgent() says which look
-- shows. Optional skin tokens (worked out from title/gilt/giltFaint/status/panel when missing):
-- card.titleAction, card.titleInfo, card.edgeInfo, card.statusInfo, card.panelInfoAlpha.
-- lib.FitLabel(fontString, width, text, short) (since 63): a small label under an icon kept to the
-- icon's width: one line, `short` (or the first word) when `text` is too wide, cut at the edge after that.
-- ns.MakeCard(name, { width = 230, clickable = false }): clickable cards take clicks while locked
-- (the addon sets OnMouseUp); other cards only take mouse-over and the right button (left clicks
-- go through to the world under them)
-- Dismiss (since 62): a right-click on a card (or its cast overlay) hides it until it would have
-- hidden by itself: the module's next card:Hide() while not in combat, mounted, dead or quiet
-- (ns.BuffsAway) ends the dismissal, so the card is back the next time the problem shows up. A hide
-- during such a pause ends it too when no card:Show() follows within 3 s after the pause.
-- card:Dismiss() does it from code; card.dismissed says whether it is. lib.MakeDismissable(ns, frame)
-- gives any card-like frame the same (the buff timers' icon frame).
-- Every box (since 77; the dock since 78): ns.MakeMovable makes each movable frame that isn't a card minimizable
-- (lib.MakeMinimizable): a right-click puts it in the dock, one small bar shared by every Bound
-- addon ("Minimized (n)"; a click opens the list, a click on a name brings that box back; drag it to
-- move it). Saved per frame (db.minimized[key]), so it stays minimized after a reload. Unlocked
-- frames always show. LibBound's own frames opt out (MakeMovable's third argument). A protected
-- frame (secure buttons inside) can't hide in combat: it fades almost away and hides once the
-- fight is over. lib.RightClickDismiss(ns, button, box) makes a secure button
-- inside a box call box:Dismiss() (minimize) on a right-click instead of casting (type2 = "none").
-- frame.canMinimize (since 93): a function; while it returns false a right-click on the box does
-- nothing and its clicks go through to the world (the DoT frames' "Can be minimized" switch).
-- Dead or a ghost (since 67): every card hides (not while unlocked) and comes back once alive
-- when the module still wanted it; lib.PlayerDead() says whether that is now. The loader calls
-- card:SyncLife() on PLAYER_DEAD/ALIVE/UNGHOST, then every module's Update.
local lib = LibStub("LibBound-1.0")
if not lib or not lib.installing then return end -- this copy lost to a newer one (Core.lua)

lib.DISMISS_HINT = "Right-click: dismiss until it is fixed"

local function SetGradient(tex, top, bottom)
	-- newer clients take colour objects, older ones plain numbers
	if CreateColor and pcall(tex.SetGradient, tex, "VERTICAL", CreateColor(unpack(bottom)), CreateColor(unpack(top))) then return end
	pcall(tex.SetGradientAlpha, tex, "VERTICAL", bottom[1], bottom[2], bottom[3], bottom[4], top[1], top[2], top[3], top[4])
end

-- the frame's mouse while locked: hover for the tooltip, the right button to dismiss, left clicks
-- through to the world. Without SetPassThroughButtons the card takes no clicks at all, as before.
function lib.CardMouse(ns, f)
	if not f.SetMouseClickEnabled then return end
	if ns.unlocked then
		pcall(f.SetPassThroughButtons, f)
		f:EnableMouse(true)
		return
	end
	if f.clickable then f:EnableMouse(true) return end
	f:SetMouseMotionEnabled(true)
	-- nothing to do with a right-click (93): every button goes through
	if f.canMinimize and not f.canMinimize() then f:SetMouseClickEnabled(false) return end
	local ok = f.SetPassThroughButtons and pcall(f.SetPassThroughButtons, f, "LeftButton", "MiddleButton", "Button4", "Button5")
	f:SetMouseClickEnabled(ok and true or false)
end

-- dead or a ghost (since 67): every card stays hidden, the loader refreshes the modules when that ends
function lib.PlayerDead()
	local ok, d = pcall(UnitIsDeadOrGhost, "player")
	return ok and not lib.IsSecret(d) and d and true or false
end

-- not a resolution when the card hides for one of these: the dismissal stays
local function Paused(ns)
	if ns.unlocked or ns.InCombat() then return true end
	local ok, m = pcall(IsMounted)
	if ok and not lib.IsSecret(m) and m then return true end
	if lib.PlayerDead() then return true end
	return ns.BuffsAway ~= nil and ns.BuffsAway()
end

local function Locked(c) return InCombatLockdown() and c:IsProtected() end

-- runs fn once combat lockdown has ended (77)
local afterCombat, afterFrame = {}, nil
function lib.AfterCombat(fn)
	if not InCombatLockdown() then fn() return end
	afterCombat[#afterCombat + 1] = fn
	if not afterFrame then
		afterFrame = CreateFrame("Frame")
		afterFrame:SetScript("OnEvent", function()
			local list = afterCombat
			afterCombat = {}
			for _, f in ipairs(list) do pcall(f) end
		end)
	end
	afterFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
end

function lib.MakeDismissable(ns, c)
	c.isDismissable = true -- MakeMovable leaves these alone (77)
	local rawShow, rawHide = c.Show, c.Hide
	-- while dismissed the module still calls Show() as long as the problem lasts; a Hide() from it
	-- then means the problem went away, unless it hides for a passing reason (Paused)
	-- A Hide() during a pause may also hide a fix (a buff renewed in combat), and a module that
	-- remembers its state won't hide again: so after the pause, no Show() for 3 s ends it too.
	local watch
	local function Watch()
		if watch then return end
		local calm = 0
		watch = C_Timer.NewTicker(1, function()
			if not c.pending or not c.dismissed then calm = 3
			elseif Paused(ns) then calm = 0
			else calm = calm + 1 end
			if calm >= 3 then
				if c.pending and c.dismissed then c.dismissed = nil end
				c.pending = nil
				watch:Cancel(); watch = nil
			end
		end)
	end
	function c:Show()
		if not ns.unlocked and lib.PlayerDead() and not Locked(self) then -- dead or a ghost: nothing to do yet (67)
			self.deadWanted = true; rawHide(self)
			return
		end
		if self.dismissed and not ns.unlocked then
			self.pending = nil -- still wanted: the problem is still there
			if not Locked(self) then rawHide(self) end
			return
		end
		rawShow(self)
	end
	function c:Hide()
		self.deadWanted = nil
		if self.dismissed then
			if Paused(ns) then self.pending = true; Watch() else self.dismissed, self.pending = nil, nil end
		end
		rawHide(self)
	end
	-- dying and coming back (67): a module that remembers its state won't call Show() or Hide()
	-- again, so the card itself hides while dead and comes back when it was still wanted
	function c:SyncLife()
		if ns.unlocked then return end
		if Locked(self) then -- a protected box can't hide or show in combat: once it's over (77)
			lib.AfterCombat(function() self:SyncLife() end)
			return
		end
		if lib.PlayerDead() then
			if self:IsShown() then self.deadWanted = true; rawHide(self) end
		elseif self.deadWanted then
			self.deadWanted = nil
			self:Show()
		end
	end
	ns.lifeCards = ns.lifeCards or {}
	ns.lifeCards[#ns.lifeCards + 1] = c
	-- SetShown goes through Show/Hide, or a module using it would undo a dismissal (77)
	function c:SetShown(on) if on then self:Show() else self:Hide() end end
	function c:Dismiss()
		if ns.unlocked or not self:IsShown() then return end
		self.dismissed = true
		rawHide(self)
		if GameTooltip:GetOwner() == self or (self.overlay and GameTooltip:GetOwner() == self.overlay) then GameTooltip:Hide() end
		if self.overlay and not InCombatLockdown() then self.overlay.spell = nil; self.overlay:Hide() end
	end
	c:HookScript("OnMouseUp", function(self, button)
		if button == "RightButton" and not ns.unlocked then self:Dismiss() end
	end)
	if not Locked(c) then lib.CardMouse(ns, c) end
end

-- The dock (77): one bar for every Bound addon (the lib table is shared), shown while anything is
-- minimized. Its position is saved in every registered addon's db (dockPoint) and read from the
-- first that has one, so it survives any one addon being turned off.
lib.dock = lib.dock or { entries = {} }
local dock = lib.dock
local ROW_H, DOCK_W = 18, 170

-- The bar stays put when the list opens: growing down it is anchored by its top, growing up by its
-- bottom (dockGrow "Down"/"Up", since 80; a right-click on the bar switches). headerY is where the
-- bar's own row sits, so switching keeps it in place.
local HEAD_H = ROW_H + 4
local function DockAnchor(left, headTop)
	local f = dock.frame
	f:ClearAllPoints()
	if dock.grow == "Up" then
		f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, headTop - HEAD_H)
	else
		f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, headTop)
	end
end
-- the bar row's top edge, whichever way the dock grows
local function HeadTop()
	local f = dock.frame
	if dock.grow == "Up" then return (f:GetBottom() or 0) + HEAD_H end
	return f:GetTop() or 0
end
local function DockSave()
	local f = dock.frame
	local left = f:GetLeft()
	if not left then return end
	DockAnchor(left, HeadTop())
	local point, _, rel, x, y = f:GetPoint(1)
	for _, e in ipairs(dock.entries) do
		if e.ns.db then e.ns.db.dockPoint = { point, "UIParent", rel, x, y }; e.ns.db.dockGrow = dock.grow end
	end
end

local function DockFrame(ns)
	if dock.frame then return dock.frame end
	local f = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
	f:SetSize(DOCK_W, ROW_H + 4)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	if ns.UI and ns.UI.Box then ns.UI.Box(f, 0.9) end
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.text:SetJustifyH("LEFT")
	f.rows = {}
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); DockSave() end)
	f:SetScript("OnClick", function(self, button)
		if button == "RightButton" then -- grow the other way, the bar stays where it is
			local left, top = self:GetLeft(), HeadTop()
			dock.grow = dock.grow == "Up" and "Down" or "Up"
			if left then DockAnchor(left, top) end
			DockSave()
		else
			dock.open = not dock.open
		end
		lib.DockRefresh()
	end)
	f:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Minimized frames")
		GameTooltip:AddLine("Click: the list. Click a name: show it again. Drag: move.", 0.6, 0.9, 1)
		GameTooltip:AddLine("Right-click: open " .. (dock.grow == "Up" and "downward" or "upward") .. " instead", 0.6, 0.9, 1)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f:Hide()
	dock.frame = f
	return f
end

local function DockRow(f, i)
	local r = f.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, f)
	r:SetHeight(ROW_H)
	r:RegisterForClicks("LeftButtonUp")
	r.hl = r:CreateTexture(nil, "HIGHLIGHT"); r.hl:SetAllPoints(); r.hl:SetColorTexture(1, 1, 1, 0.08)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.text:SetPoint("LEFT", 4, 0); r.text:SetPoint("RIGHT", -4, 0); r.text:SetJustifyH("LEFT")
	r:SetScript("OnClick", function(self) if self.entry then self.entry.c:Restore() end end)
	f.rows[i] = r
	return r
end

function lib.DockRefresh()
	-- unlocked: the dock shows too (closed), so it can be placed with the other frames (78)
	local list, unlocked = {}, false
	for _, e in ipairs(dock.entries) do
		local db = e.ns.db
		if e.ns.unlocked then unlocked = true end
		if db and db.minimized and db.minimized[e.key] then list[#list + 1] = e end
	end
	if #list == 0 and not unlocked and not dock.frame then return end
	if not dock.entries[1] then return end
	local f = DockFrame(list[1] and list[1].ns or dock.entries[1].ns)
	if #list == 0 and not unlocked then f:Hide() return end
	if not f.placed then
		f.placed = true
		local pt
		for _, e in ipairs(dock.entries) do
			if e.ns.db and e.ns.db.dockPoint and not pt then pt = e.ns.db.dockPoint; dock.grow = e.ns.db.dockGrow end
		end
		f:ClearAllPoints()
		if pt then f:SetPoint(pt[1], UIParent, pt[3], pt[4], pt[5]) else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
		if f:GetLeft() then DockAnchor(f:GetLeft(), HeadTop()) end -- an older save may use another point
	end
	local up = dock.grow == "Up"
	f.text:ClearAllPoints()
	if up then f.text:SetPoint("BOTTOMLEFT", 6, 6); f.text:SetPoint("BOTTOMRIGHT", -6, 6)
	else f.text:SetPoint("TOPLEFT", 6, -5); f.text:SetPoint("TOPRIGHT", -6, -5) end
	f.text:SetText(unlocked and ("Minimized (%d)  drag to move"):format(#list)
		or ("Minimized (%d)  %s"):format(#list, dock.open and "-" or "+"))
	local shown = (dock.open and not unlocked) and #list or 0
	for i = 1, math.max(shown, #f.rows) do
		local r = i <= shown and DockRow(f, i) or f.rows[i]
		if i <= shown then
			local y = (ROW_H + 2) + (i - 1) * ROW_H
			r:ClearAllPoints()
			if up then r:SetPoint("BOTTOMLEFT", 4, y); r:SetPoint("BOTTOMRIGHT", -4, y)
			else r:SetPoint("TOPLEFT", 4, -y); r:SetPoint("TOPRIGHT", -4, -y) end
			local e = list[i]
			r.entry = e
			local title = (e.ns.cfg and e.ns.cfg.title) or e.ns.addonName
			r.text:SetText(e.label .. "  |cff888888" .. title .. "|r")
			r:SetAlpha(e.wanted() and 1 or 0.5) -- dim: it wouldn't show right now anyway
			r:Show()
		elseif r then
			r:Hide(); r.entry = nil
		end
	end
	f:SetHeight(ROW_H + 4 + shown * ROW_H + (shown > 0 and 4 or 0))
	f:Show()
end

-- A box a right-click minimizes into the dock (77). The module keeps calling Show/Hide; while
-- minimized a Show leaves the frame hidden.
function lib.MakeMinimizable(ns, c, key)
	c.isDismissable = true
	local rawShow, rawHide = c.Show, c.Hide
	local wanted = c:IsShown() -- a frame shown already (new frames are) counts as wanted
	local function Minimized()
		return not ns.unlocked and ns.db.minimized ~= nil and ns.db.minimized[key] == true
	end
	local label = (c:GetName() or key):gsub("^" .. ns.addonName, ""):gsub("Frame$", "")
	local queued -- one AfterCombat at a time: modules call Show on every update
	local Apply
	local function Later()
		if queued then return end
		queued = true
		lib.AfterCombat(function() queued = nil; Apply() end)
	end
	-- the frame out of the way while minimized (faded while it can't hide), back otherwise
	function Apply()
		if Minimized() and wanted then
			-- fadeOnly (since 83): a frame holding the game's containers is never hidden in combat
			if Locked(c) or (c.fadeOnly and InCombatLockdown()) then
				c.fadeAlpha = c.fadeAlpha or c:GetAlpha(); c:SetAlpha(0.15)
				Later()
			else
				if c.fadeAlpha then c:SetAlpha(c.fadeAlpha); c.fadeAlpha = nil end
				rawHide(c)
			end
		else
			if c.fadeAlpha then c:SetAlpha(c.fadeAlpha); c.fadeAlpha = nil end
			if wanted and not c:IsShown() then
				if Locked(c) then Later() else rawShow(c) end
			end
		end
	end
	function c:Show()
		local was = wanted
		wanted = true
		if Minimized() then Apply(); if not was then lib.DockRefresh() end return end -- dock row brightens
		rawShow(self)
	end
	function c:Hide()
		local was = wanted
		wanted = false
		if was and Minimized() then lib.DockRefresh() end -- dock row dims
		if self.fadeAlpha then self:SetAlpha(self.fadeAlpha); self.fadeAlpha = nil end
		rawHide(self)
	end
	function c:SetShown(on) if on then self:Show() else self:Hide() end end
	function c:Dismiss() -- minimize (the name RightClickDismiss and card code use)
		if ns.unlocked or not wanted or (c.canMinimize and not c.canMinimize()) then return end
		ns.db.minimized = ns.db.minimized or {}
		ns.db.minimized[key] = true
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
		Apply()
		lib.DockRefresh()
	end
	function c:Restore()
		if ns.db.minimized then ns.db.minimized[key] = nil end
		Apply()
		lib.DockRefresh()
	end
	c:HookScript("OnMouseUp", function(self, button)
		if button == "RightButton" and not ns.unlocked then self:Dismiss() end
	end)
	dock.entries[#dock.entries + 1] = { ns = ns, c = c, key = key, label = label, wanted = function() return wanted end }
	-- unlocking shows every frame; locking again puts the minimized ones back
	ns.minimizables = ns.minimizables or {}
	ns.minimizables[#ns.minimizables + 1] = Apply
	if not Locked(c) then lib.CardMouse(ns, c) end
	Apply()
	lib.DockRefresh()
end

-- a secure button inside a box: left-click keeps its action, right-click minimizes the box (77)
function lib.RightClickDismiss(ns, btn, box)
	if not InCombatLockdown() then btn:SetAttribute("type2", "none") end
	btn:HookScript("OnMouseUp", function(_, button)
		if button == "RightButton" and not ns.unlocked and box.Dismiss then box:Dismiss() end
	end)
end

-- a small label under an icon, one line, no wider than the icon: the full text when it fits, else
-- `short` (or the first word), else the game cuts it at the edge. Plain strings only (no secrets).
function lib.FitLabel(fs, width, text, short)
	text = text or ""
	fs:SetWordWrap(false)
	if fs.SetMaxLines then fs:SetMaxLines(1) end
	fs:SetWidth(0) -- unbounded while measuring (GetStringWidth on clients without the Unbounded one)
	fs:SetText(text)
	local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
	local ok, w = pcall(measure, fs)
	fs:SetWidth(width)
	if text == "" or not ok or type(w) ~= "number" or w <= width then return end
	fs:SetText(short or text:match("^(%S+)") or text)
end

local function Mix(c, to, k) -- colour c moved k of the way to colour `to`
	return { c[1] + (to[1] - c[1]) * k, c[2] + (to[2] - c[2]) * k, c[3] + (to[3] - c[3]) * k, c[4] or 1 }
end

function lib.InstallCards(ns)
	local MEDIA = ns.MEDIA
	local CARD = setmetatable({}, { __index = function(_, k) return ns.UI.CARD[k] end })

	function ns.MakeCard(name, opts)
		opts = opts or {}
		local W, H, ICON = opts.width or 230, 56, 34
		local c = CreateFrame("Frame", name, UIParent)
		c.clickable = opts.clickable and true or false
		if c.clickable then c:EnableMouse(true) end
		c:SetSize(W, H)
		c:SetFrameStrata("LOW")
		c:SetClipsChildren(true) -- the light behind the icon is larger than the card
		c:Hide()

		-- panel, light from above, double rule
		local outer = c:CreateTexture(nil, "BACKGROUND", nil, 0)
		outer:SetAllPoints(); outer:SetColorTexture(unpack(CARD.gilt))
		local inner = c:CreateTexture(nil, "BACKGROUND", nil, 1)
		inner:SetPoint("TOPLEFT", 1, -1); inner:SetPoint("BOTTOMRIGHT", -1, 1)
		inner:SetColorTexture(unpack(CARD.panel))
		if CARD.frost then
			local glass = c:CreateTexture(nil, "BACKGROUND", nil, 2)
			glass:SetPoint("TOPLEFT", 1, -1); glass:SetPoint("BOTTOMRIGHT", -1, 1)
			glass:SetTexture(MEDIA .. CARD.frost, "REPEAT", "REPEAT")
			glass:SetHorizTile(true); glass:SetVertTile(true)
			glass:SetVertexColor(unpack(CARD.frostTint or { 0.75, 0.92, 1, 0.10 }))
		end
		if CARD.crest then
			local crest = c:CreateTexture(nil, "BACKGROUND", nil, 2)
			ns.SetEmblem(crest, CARD.crest)
			crest:SetSize(H * 1.8, H * 1.8)
			crest:SetPoint("CENTER", c, "RIGHT", -H * 0.45, -H * 0.1)
			crest:SetVertexColor(unpack(CARD.crestTint or { 1, 1, 1, 0.16 }))
		end
		local light = c:CreateTexture(nil, "BACKGROUND", nil, 3)
		light:SetPoint("TOPLEFT", 1, -1); light:SetPoint("TOPRIGHT", -1, -1); light:SetHeight(H * 0.6)
		light:SetColorTexture(1, 1, 1, 1)
		SetGradient(light, CARD.light, { CARD.light[1], CARD.light[2], CARD.light[3], 0 })
		local rules = {}
		local function Rule(p1, p2, horizontal)
			local t = c:CreateTexture(nil, "BACKGROUND", nil, 4)
			t:SetColorTexture(unpack(CARD.giltFaint))
			t:SetPoint(p1[1], p1[2], p1[3]); t:SetPoint(p2[1], p2[2], p2[3])
			if horizontal then t:SetHeight(1) else t:SetWidth(1) end
			rules[#rules + 1] = t
		end
		Rule({ "TOPLEFT", 4, -4 }, { "TOPRIGHT", -4, -4 }, true)
		Rule({ "BOTTOMLEFT", 4, 4 }, { "BOTTOMRIGHT", -4, 4 }, true)
		Rule({ "TOPLEFT", 4, -4 }, { "BOTTOMLEFT", 4, 4 }, false)
		Rule({ "TOPRIGHT", -4, -4 }, { "BOTTOMRIGHT", -4, 4 }, false)

		local glowFrame = CreateFrame("Frame", nil, c)
		glowFrame:SetAllPoints()
		local medal = CreateFrame("Frame", nil, c)
		medal:SetSize(ICON + 6, ICON + 6); medal:SetPoint("LEFT", 9, 0)
		medal:SetFrameLevel(glowFrame:GetFrameLevel() + 2)

		-- the light behind the icon (a skin with `burst`): turns slowly and breathes while glowing
		local rays, turn, breathe
		if CARD.burst then
			rays = glowFrame:CreateTexture(nil, "ARTWORK")
			rays:SetTexture(MEDIA .. CARD.burst); rays:SetBlendMode("ADD")
			rays:SetSize(ICON * 2.3, ICON * 2.3); rays:SetPoint("CENTER", medal)
			rays:SetVertexColor(unpack(CARD.rays)); rays:SetAlpha(0.55)
			turn = rays:CreateAnimationGroup()
			turn:SetLooping("REPEAT")
			local spin = turn:CreateAnimation("Rotation")
			spin:SetDegrees(-360); spin:SetDuration(CARD.spin or 90) -- you feel it more than see it
			breathe = rays:CreateAnimationGroup()
			breathe:SetLooping("BOUNCE")
			local a = breathe:CreateAnimation("Alpha")
			a:SetFromAlpha(0.45); a:SetToAlpha(0.95); a:SetDuration(2.2); a:SetSmoothing("IN_OUT")
		end

		-- a breathing rim (a skin with `breathe`): a soft glow along the edge while the card glows
		local rim, rimPulse
		if CARD.breathe then
			rim = glowFrame:CreateTexture(nil, "ARTWORK")
			rim:SetPoint("TOPLEFT", 0, 0); rim:SetPoint("BOTTOMRIGHT", 0, 0)
			if CARD.rim then rim:SetTexture(MEDIA .. CARD.rim) else rim:SetColorTexture(1, 1, 1, 1) end
			rim:SetBlendMode("ADD")
			rim:SetVertexColor(unpack(CARD.rays))
			rim:SetAlpha(0)
			rimPulse = rim:CreateAnimationGroup()
			rimPulse:SetLooping("BOUNCE")
			local a = rimPulse:CreateAnimation("Alpha")
			a:SetFromAlpha(0.15); a:SetToAlpha(0.55); a:SetDuration(CARD.breatheTime or 2.5); a:SetSmoothing("IN_OUT")
		end

		local icon = medal:CreateTexture(nil, "ARTWORK")
		icon:SetSize(ICON, ICON); icon:SetPoint("CENTER")
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		local masked = not CARD.round -- square skins skip the mask and frame the icon in 1px
		if masked then
			local edge = medal:CreateTexture(nil, "BACKGROUND")
			edge:SetPoint("TOPLEFT", icon, -1, 1); edge:SetPoint("BOTTOMRIGHT", icon, 1, -1)
			edge:SetColorTexture(unpack(CARD.iconEdge or { 0, 0, 0, 1 }))
		elseif medal.CreateMaskTexture and icon.AddMaskTexture then
			local ok, mask = pcall(medal.CreateMaskTexture, medal)
			if ok and mask then
				mask:SetTexture(MEDIA .. "RoundMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
				mask:SetAllPoints(icon)
				masked = pcall(icon.AddMaskTexture, icon, mask)
			end
		end
		if not masked and icon.SetMask then pcall(icon.SetMask, icon, MEDIA .. "RoundMask") end
		if CARD.ring then
			local ring = medal:CreateTexture(nil, "OVERLAY")
			ring:SetTexture(MEDIA .. CARD.ring); ring:SetAllPoints()
		end
		for _, p in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
			if CARD.studs then
				local stud = medal:CreateTexture(nil, "OVERLAY")
				stud:SetTexture(MEDIA .. CARD.studs); stud:SetSize(9, 9)
				stud:SetPoint(p, c, p, 0, 0)
			end
			if CARD.shards then
				-- the shard texture points into the top-left corner; mirror it for the others
				local shard = medal:CreateTexture(nil, "OVERLAY")
				shard:SetTexture(MEDIA .. CARD.shards); shard:SetSize(12, 12)
				shard:SetPoint(p, c, p, 0, 0)
				local l, r = p:find("RIGHT") and 1 or 0, p:find("RIGHT") and 0 or 1
				local t, b = p:find("BOTTOM") and 1 or 0, p:find("BOTTOM") and 0 or 1
				shard:SetTexCoord(l, r, t, b)
				shard:SetVertexColor(unpack(CARD.shardTint or CARD.gilt))
			end
		end

		local title = medal:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		if not ns.UI.SetFont(title, "card", 16) then title:SetFontObject("GameFontNormalLarge") end
		title:SetPoint("BOTTOMLEFT", medal, "RIGHT", 11, 0); title:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		title:SetJustifyH("LEFT"); title:SetTextColor(unpack(CARD.title)); title:SetWordWrap(false)
		title:SetShadowColor(0, 0, 0, 1); title:SetShadowOffset(1, -1)
		local status = medal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		status:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3); status:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		status:SetJustifyH("LEFT"); status:SetTextColor(unpack(CARD.status)); status:SetWordWrap(false)

		-- the two looks (ACTION / INFO), from the skin's own colours when it has no tokens for them
		local panelC, giltFaintC = CARD.panel, CARD.giltFaint
		local LOOK = {
			action = {
				edge = CARD.glowEdge or CARD.gilt,
				title = CARD.titleAction or Mix(CARD.title, { 1, 1, 1 }, 0.4),
				status = CARD.status,
				rule = giltFaintC,
				panelA = panelC[4] or 1,
			},
			info = {
				edge = CARD.edgeInfo or Mix(CARD.gilt, panelC, 0.35),
				title = CARD.titleInfo or Mix(CARD.title, panelC, 0.25),
				status = CARD.statusInfo or Mix(CARD.status, panelC, 0.2),
				rule = { giltFaintC[1], giltFaintC[2], giltFaintC[3], (giltFaintC[4] or 1) * 0.6 },
				panelA = (panelC[4] or 1) * (CARD.panelInfoAlpha or 0.82),
			},
		}

		local faded, glowing = false, false
		local statusUrgent, urgentSet = false, nil -- urgentSet: SetUrgent's choice, nil = by glow/status
		local function IsUrgent()
			if urgentSet ~= nil then return urgentSet end
			return glowing or statusUrgent
		end
		local function Look()
			local L = IsUrgent() and LOOK.action or LOOK.info
			outer:SetColorTexture(unpack(L.edge))
			inner:SetColorTexture(panelC[1], panelC[2], panelC[3], L.panelA)
			for _, t in ipairs(rules) do t:SetColorTexture(unpack(L.rule)) end
			title:SetTextColor(L.title[1], L.title[2], L.title[3])
			local s = statusUrgent and CARD.urgent or L.status
			status:SetTextColor(s[1], s[2], s[3])
		end
		local function Light()
			if rays then
				rays:SetVertexColor(unpack(faded and CARD.raysFaded or CARD.rays))
				if glowing and not faded then
					if not turn:IsPlaying() then turn:Play() end
					if not breathe:IsPlaying() then breathe:Play() end
				else
					breathe:Stop()
					rays:SetAlpha(faded and 0.18 or 0.55)
					if faded then turn:Pause() elseif glowing and not turn:IsPlaying() then turn:Play() end
				end
			end
			if rim then
				if glowing and not faded then
					if not rimPulse:IsPlaying() then rimPulse:Play() end
				else
					rimPulse:Stop(); rim:SetAlpha(0)
				end
			end
			Look() -- the edge follows the look (ACTION: glowEdge; INFO: dimmer)
		end

		function c:SetIcon(tex) icon:SetTexture(tex) end
		function c:SetTitle(text) title:SetText(text or "") end
		function c:SetStatus(text, urgent)
			status:SetText(text or "")
			statusUrgent = urgent and true or false
			Look()
		end
		-- true: ACTION look, false: INFO look, nil: by glow and urgent status (the default)
		function c:SetUrgent(on)
			if on == nil then urgentSet = nil else urgentSet = on and true or false end
			Look()
		end
		function c:SetFaded(on)
			faded = on and true or false
			icon:SetDesaturated(faded)
			Light()
		end
		function c:Glow(on)
			glowing = on and true or false
			if turn and not glowing then turn:Stop() end
			Light()
		end
		-- a plain-word explanation in the card's tooltip (when the player keeps explanations on);
		-- cards then take mouse-over but not clicks, so the world under them stays clickable
		function c:SetExplain(text)
			c.explain = text
			lib.CardMouse(ns, c)
		end
		c:SetScript("OnEnter", function(self)
			if not self.explain or not ns.db.explain or ns.unlocked then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(title:GetText() or "")
			GameTooltip:AddLine(self.explain, 1, 1, 1, true)
			GameTooltip:AddLine(lib.DISMISS_HINT, 0.6, 0.9, 1)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		c.icon, c.titleText, c.statusText = icon, title, status
		c.IsGlowing = function() return glowing end
		c.IsFaded = function() return faded end
		c.IsUrgent = function() return IsUrgent() end
		Look()
		lib.MakeDismissable(ns, c)
		return c
	end
end
