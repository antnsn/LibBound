---
title: Cards
parent: API reference
nav_order: 2
description: ns.MakeCard and the card methods (Card.lua).
---

# Cards
{: .no_toc }

`Card.lua`: the one look for reminders. `ns.MakeCard` exists after `Bound.InstallSkin(ns, ...)`, which calls `lib.InstallCards(ns)`.

1. TOC
{:toc}

The header comment:

```lua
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
-- ns.MakeCard(name, { width = 230, clickable = false }): clickable cards take clicks while locked
-- (the addon sets OnMouseUp); other cards only take mouse-over and the right button (left clicks
-- go through to the world under them)
-- Dismiss (since 62): a right-click on a card (or its cast overlay) hides it until it would have
-- hidden by itself: the module's next card:Hide() while not in combat, mounted, dead or quiet
-- (ns.BuffsAway) ends the dismissal, so the card is back the next time the problem shows up. A hide
-- during such a pause ends it too when no card:Show() follows within 3 s after the pause.
-- card:Dismiss() does it from code; card.dismissed says whether it is. lib.MakeDismissable(ns, frame)
-- gives any card-like frame the same (the buff timers' icon frame).
```

## ns.MakeCard

```lua
local card = ns.MakeCard(name, opts)
```

| Parameter | What it is |
| --- | --- |
| `name` | The frame's global name, e.g. `"DreamboundReagentsFrame"`. |
| `opts.width` | Width in pixels. Default 230. The height is always 56, the icon 34. |
| `opts.clickable` | `true`: the card takes mouse clicks even while locked. The addon sets its own `OnMouseUp`. Default `false`. |

**Returns** a `Frame` on `UIParent`, strata `LOW`, hidden. It is not secure, so it can show and hide in combat. To cast on click, lay an [overlay](overlays.html) over it.

Make cards in a module's `Init`, then `ns.MakeMovable(card, key)` and `ns.ApplyPoint(card, key)`.

## Card methods

### SetIcon(tex)

```lua
card:SetIcon(tex)
```

The icon texture: a file ID or path.

### SetTitle(text)

```lua
card:SetTitle(text)
```

The title line, in the skin's `card` font and `card.title` color. `nil` clears it.

### SetStatus(text, urgent)

```lua
card:SetStatus(text, urgent)
```

The line under the title. `urgent = true` uses the skin's `card.urgent` color (red in every skin), else `card.status`.

### SetFaded(on)

```lua
card:SetFaded(on)
```

Desaturates the icon and dims the light behind it. Buff timers use it for the "has run out" state.

### Glow(on)

```lua
card:Glow(on)
```

Turns the card's "needs you" look on or off. With a `burst` skin the light behind the icon turns and breathes; with `breathe` the rim breathes; with neither, the outer edge takes the skin's `card.glowEdge` color. A faded card does not animate.

### SetUrgent(on)

```lua
card:SetUrgent(on) -- true, false or nil
```

Since 63. A card has two looks. **Action** (something to do now): the outer edge in `card.glowEdge`, a brighter title, the panel at full alpha. **Info** (a running timer, nothing to do yet): a dimmer edge, title and status, the panel a little more see-through. Without a call, a card is Action while it glows (`Glow(true)`) or its status is urgent, else Info. `SetUrgent(true|false)` fixes the look; `nil` goes back to that rule. `card.IsUrgent()` says which look shows. The buff timers set it: countdown = Info, "has run out" = Action. Optional skin tokens: `card.titleAction`, `titleInfo`, `edgeInfo`, `statusInfo`, `panelInfoAlpha`; without them the colors are derived from `title`, `gilt`, `status`, `panel` and `glowEdge`.

### lib.FitLabel(fontString, width, text, short)

Since 63. Keeps a small label under an icon on one line within `width`: the full `text` when it fits, else `short` (or the first word); the game cuts what is still too wide.

### SetExplain(text)

```lua
card:SetExplain(text)
```

A plain-word explanation in the card's tooltip, shown while `ns.db.explain` is on and the frames are locked. The tooltip shows the title, the text and "Right-click: dismiss until it is fixed".

### Dismiss() (since 62)

```lua
card:Dismiss()
```

What a right-click on the card or its [cast overlay](overlays.html) does: the card and its overlay hide, and `card:Show()` keeps it hidden. The dismissal ends at the module's next `card:Hide()` made while the player is not in combat, mounted, dead or quiet (`ns.BuffsAway()`): that hide means the problem went away, so the card shows again the next time the module asks. A hide for one of those passing reasons keeps it for now; if the module doesn't ask for the card again within 3 seconds after the pause, the problem was fixed meanwhile and the dismissal ends. Moving the frames (`/<addon> unlock`) shows dismissed cards so they can be placed. A hidden overlay drops out of the buff key too.

Mouse while locked (since 62): every card takes mouse-over and the right button; left, middle and side clicks go through to the world under it (`SetPassThroughButtons`). Where the client lacks that, a card takes no clicks, as before 62, and only its overlay dismisses. `clickable` cards take every click.

`lib.MakeDismissable(ns, frame)` gives another card-like frame the same (the buff timers' icon frame uses it).

### Every box (since 77)

`ns.MakeMovable(frame, key, noDismiss)` makes every movable frame that isn't dismissable yet a box: `lib.MakeDismissable(ns, frame, { untilLoad = true })`. Right-click hides it; a box that hides by itself comes back the next time it is needed, one that never hides comes back after a loading screen (`untilLoad`). Unlocked frames always show. A frame that is a `Button` keeps its own left click (`frame.clickable`). LibBound's own frames pass `noDismiss = true` (Cleanse, combo bar, power bar, watchers, weapon stone, buff key).

A protected box (one with secure buttons inside) can't hide in combat: a right-click there fades it to 0.15 and it hides once the fight is over (`lib.AfterCombat(fn)` runs `fn` after combat lockdown ends). Its death sync waits for the end of combat too.

`lib.RightClickDismiss(ns, button, box)`: a secure button inside a box keeps its left-click action, gets `type2 = "none"` (out of combat) and hides the box on a right-click.

`frame.isDismissable` is true once a frame has this.

### Dead or a ghost (since 67)

While the player is dead or a ghost, every card stays hidden (not while the frames are unlocked), so nothing nags on the run back to the body. `lib.PlayerDead()` says whether that is now. On `PLAYER_DEAD`, `PLAYER_ALIVE` and `PLAYER_UNGHOST` the loader calls `card:SyncLife()` on every card, then every module's `Update` (not `Layout`: you can die in a fight). `SyncLife` hides a shown card at death and shows it again once alive if the module never hid it meanwhile, so modules that only call `Show()` on a change (the buff timers) come back too.

## Fields

| Field | What it is |
| --- | --- |
| `card.icon`, `card.titleText`, `card.statusText` | The icon texture and the two font strings. |
| `card.clickable` | From `opts.clickable`. |
| `card.explain` | The text from `SetExplain`. |
| `card.dismissed` | `true` while dismissed (since 62). |
| `card.overlay` | Its cast overlay, set by `ns.CastOverlay(card)` (since 62). |
| `card.IsGlowing()`, `card.IsFaded()` | The current state. Plain functions: call with `.`, not `:`. |

## The skin's card section

Every color and texture comes from the active skin's `card` table. The fields `Card.lua` reads:

| Field | What it does |
| --- | --- |
| `panel` | The panel color. |
| `gilt` | The outer edge color. |
| `giltFaint` | The inner rule color. |
| `light` | Light from above (a gradient over the top 60%). |
| `rays`, `raysFaded` | Color of the burst and the rim, normal and faded. |
| `title`, `status`, `urgent` | Text colors. |
| `glowEdge` | The edge color while glowing, for a skin without `burst` or `breathe`. |
| `iconEdge` | The 1 px frame around a square icon. Default black. |
| `burst`, `spin` | Texture of the light behind the icon, and its turn time in seconds (default 90). |
| `ring`, `round` | A ring texture around the icon; `round = true` masks the icon round with `Media/RoundMask`. |
| `studs` | Corner ornament texture (9 px). |
| `frost`, `frostTint` | A tiled texture over the panel and its tint. |
| `shards`, `shardTint` | Corner texture (12 px) pointing into the top-left corner, mirrored for the others. |
| `crest`, `crestTint` | A large faint motif behind the right side, set with `ns.SetEmblem`. |
| `breathe`, `rim`, `breatheTime` | A breathing rim while glowing, its texture (else a plain color) and its period (default 2.5 s). |

Set a texture field to `false` to leave the part out. See [Skins](skins.html).
