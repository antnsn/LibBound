---
title: Reactive watch
parent: API reference
nav_order: 21
description: An ability shown while you can use it (Revenge, Overpower, Execute), in combat too, with an optional sound and painted look (ReactiveWatch.lua).
---

# Reactive watch (since LibBound 50)

Abilities that light up when something happens: Revenge after you block, dodge or parry, Overpower
after the target dodges, Execute below 20% health, Riposte or Counterattack after a parry. Each is
shown while you can use it, in combat too.

```lua
Bound.InstallReactiveWatch(ns, { {
  key = "revenge",                 -- settings: <key>React, <key>ReactSound, <key>ReactArt, <key>ReactPoint
  ranks = ns.DATA.revenge,         -- lowest first; the highest known rank is asked
  name = "Revenge", icon = "Interface\\Icons\\Ability_Warrior_Revenge", explain = "...",
  cooldown = 5,                    -- its cooldown in seconds, counted from your own cast
  point = { "CENTER", "UIParent", "CENTER", -50, -170 },
  art = { size = 64, file = ns.MEDIA .. "Revenge",                -- optional painted look
          loop = { file = ns.MEDIA .. "RevengeLoop", cols = 16, rows = 8, frames = 96, duration = 4 } },
} })
```

## How it knows

Unlike a buff, whether a spell can be used is not hidden in combat on Forever:
`C_Spell.IsSpellUsable` gives plain booleans, and `SPELL_UPDATE_USABLE` fires when the answer changes
(EllesmereUI and ForeverAuras rely on both). The watch asks on that event and on target, power,
target health, stance and spell changes and on `ACTIONBAR_UPDATE_USABLE`, folded into one pass per
frame. In combat it also asks ten times a second (since 53): the event can come late after a block or
dodge, so a proc shows within a tenth of a second whatever the events do. A secret answer hides the
watch instead of guessing.

- **Usable**: shown, with a lit border (classic) or the painting.
- **Only the power is short**: shown dimmed blue, like an action button.
- **On cooldown**: being usable says nothing about a cooldown, so the watch counts `cooldown`
  seconds from the player's own cast (`UNIT_SPELLCAST_SUCCEEDED`, the player only). Usable again
  during that time (a second block right after Revenge): shown grey and unlit, on the still, with a
  cooldown sweep from the watch's own numbers (`w.sweep`; the game's are secret in combat), and lit,
  with the sound, when the cooldown is over. Not usable: hidden, as always. Until LibBound 96 the
  watch stayed hidden for the whole cooldown, so a proc that came during it showed late or, when it
  ran out first, not at all.

## The painting

While hidden or unlocked (placing the frames) the watch shows `art.file`, the still. Only while it
shows in a fight does it switch to the `loop` sheet and start the flipbook; if the flipbook does not
start, the still stays, so the whole sheet never shows at once (since LibBound 51).

## Options

On the **Procs** page (shared with the proc watch; `ns.ReactiveOptions(page, UI)`): **Show <name>**
(on) with its explanation, then side by side **Painted <name>** with `art` (on) and **Sound when
<name> is ready** (off; once each time it lights up, not at login and not while only the power is
short). What those two do is said once in a note below them all (since 93: three warrior abilities
with a description on every switch ran past the page's bottom).
