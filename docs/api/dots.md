---
title: DoT watch
parent: API reference
nav_order: 22
description: Your own debuffs on your target with the time left, as bars or a timeline, drawn by the game through native AuraContainers on "target" (DotWatch.lua, since 81).
---

# DoT watch
{: .no_toc }

`DotWatch.lua` (since MINOR 81): your own debuffs on your current hostile target, each with its time left, in combat. Forever hides the target's auras from addons in instance combat (`GetAuraDataByIndex` errors with "Auras cannot be accessed when secret while tainted"), so Lua never reads them. Each debuff gets a native `AuraContainer` slot on unit `"target"` with filter `"HARMFUL|PLAYER"` (fallback `"HARMFUL"`). The game hands over its aura button. Our `StatusBar`, moving icon and seconds are made inside that button and bound with `SetDurationBar` and `SetDurationText`, so the game drains the bar, writes the seconds and shows them with the debuff. Since 84: the client binds only what the button owns ("must be the owner or a direct or indirect descendant of owner"), and in combat it refuses every call from addon code into the button's subtree, so nothing there is touched again until the fight ends. The same trick as the [proc watch](proc-watch.html), on the target.

1. TOC
{:toc}

## Installing

```lua
Bound.InstallDotWatch(ns, {
  { key = "corruption", name = "Corruption", icon = 136118, duration = 18,
    ids = { 172, 6222, 6223, 7648, 11671, 11672, 25311 } },
  { key = "agony", group = "curse", groupName = "Curses", name = "Curse of Agony", icon = 136139,
    duration = 24, ids = { 980, 1014, 6217, 11711, 11712, 11713 } },
  { key = "elements", group = "curse", name = "Curse of the Elements", icon = 136130,
    duration = 300, ids = { 1490, 11721, 11722 } },
}, { default = true })
```

| Field | Meaning |
|---|---|
| `key` | Settings key `dot_<key>` (the group's key for grouped entries) |
| `name`, `icon` | Shown on the bar or timeline icon. `icon` may be left out (since 82): the spell's own icon is used once the spellbook finds it, for Forever's own spells whose IDs aren't known beforehand |
| `ids` | Every rank's spell ID: the aura's ID. Ranks you know are also found by name in the spellbook (`C_SpellBook`), so a missing rank still works. May be `{}` for a spell whose ID is only known in game |
| `duration` | Seconds, or `{ [id] = seconds }` per rank (the highest known rank counts). Places the timeline icon and times the pulse |
| `castIDs` | Optional: casts that put it on (default `ids`) |
| `talent` | Optional: shown only when this spell is known (`IsPlayerSpell`) |
| `default` | Optional: `false` starts its switch off |
| `group`, `groupName` | Optional: debuffs that are up one at a time (curses, stings, Judgements) share one slot named `groupName` in the options. Its filter holds every member's IDs, so the game draws whichever of yours is up. The slot shows the member you cast last, before that the first one you know |

`opts.default = false` starts the whole feature off (Lightbound: its Judgement icon shows the same).

## Settings

| Key | Default | Meaning |
|---|---|---|
| `dots` | true (`opts.default`) | On or off |
| `dotLook` | `"bars"` | `"bars"`, `"timelineH"` (strip from now on the left to 30 s), `"timelineV"` (now at the bottom) |
| `dotPulse` | 3 | Pulse in the last seconds; 0 = off |
| `dotPoint` | below centre | Frame position (`<Addon>Dots`, movable, minimizes into the dock) |
| `dot_<key>` | true | One per entry or group |

The options get a page **DoTs** (`ns.DotWatchOptions`, called by Options.lua).

## How it draws

- **Bars:** one row per debuff with a dim icon and background. The game's aura button sits over the icon, and the bar inside it fills the row while the debuff is up; a debuff you haven't put on stays a dim slot. The seconds are written by the game into our text with `SetDurationText` (since 83; a refused binding leaves the bar without a number, `/dots` says `seconds false`).
- **Timelines:** each bar is `duration / 30 s` of a 200 px strip long, starting at "now", and its fill is invisible. The icon is anchored to the end of the fill (`GetStatusBarTexture()`), so as the game drains the bar the icon slides toward now, with no maths on hidden values. A debuff longer than 30 s keeps its true length (capping would drain it at the wrong speed). A clip frame of the strip's length inside the button cuts it (`SetClipsChildren`), and a small static icon past the far end shows with the debuff. The button sits at "now" on the strip; the game writes the seconds on the moving icon, inside the clip, and the debuff's icon into it with `SetIcon`, so a group shows the curse actually on the target even in combat (since 84; `/dots` reports `iconErr` if refused). Exception: the marker past the strip keeps the icon from the last layout out of combat. The pulse lights the stretch of the strip the last seconds cover.
- **Showing:** in combat with a hostile living target (a hidden answer counts as yes), and while frames are unlocked. In combat the frame shows and hides by alpha: the game's containers inside it may hold hidden values.
- **Pulse:** "seconds left < N" is a comparison Lua can't make on a hidden value, so the pulse is timed from your own cast (`UNIT_SPELLCAST_SUCCEEDED`, per target GUID when readable). It only pulses while the game shows that debuff's button on the target (a child frame's OnShow/OnHide inside the button: the game's buttons take no script hooks).

## Rules for this file

- Lua never compares, tests or does arithmetic on a value that may be secret.
- Never `SetShown` the containers once their buttons exist; errors inside `initializeFrame` are swallowed by the game (kept in `initErr`).
- The frame holds the game's containers, so it sets `fadeOnly`: minimizing it in combat fades it, and it hides when the fight ends (Card.lua, since 83). Mouse changes and in-combat re-layouts are wrapped in `pcall`; a container the client refuses to point at a new target is marked `off` and tried again on the next look (since 83).
- Built out of combat only; a `/reload` in combat waits. No `AuraContainer`: `ns.dotWatchNative == false`, the frame never shows.

## Probe

`/<slash> dots` prints, per slot: whether its container was set up, the filter, whether the game shows it (`up`), whether you know it, how many IDs it holds, whether the game handed over a button, and the last cast; then `nativeErr`, `filterErr` and `initErr` when set.
