---
title: DoT watch
parent: API reference
nav_order: 22
description: Your own debuffs on your target with the time left, as bars, drawn by the game through native AuraContainers on "target" (DotWatch.lua, since 81).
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
| `name`, `icon` | Shown on the bar and its icon. `icon` may be left out (since 82): the spell's own icon is used once the spellbook finds it, for Forever's own spells whose IDs aren't known beforehand |
| `ids` | Every rank's spell ID: the aura's ID. Ranks you know are also found by name in the spellbook (`C_SpellBook`), so a missing rank still works. May be `{}` for a spell whose ID is only known in game |
| `duration` | Seconds, or `{ [id] = seconds }` per rank (the highest known rank counts). Times the pulse |
| `castIDs` | Optional: casts that put it on (default `ids`) |
| `talent` | Optional: shown only when this spell is known (`IsPlayerSpell`), or (since 93) when the entry's name is found in the spellbook. Also for racials: Spiritbound's Hex of Weakness (a Troll priest's) has `talent = 9035` |
| `default` | Optional: `false` starts its switch off |
| `group`, `groupName` | Optional: debuffs that are up one at a time (curses, stings, Judgements) share one slot named `groupName` in the options. Its filter holds every member's IDs, so the game draws whichever of yours is up. The slot shows the member you cast last, before that the first one you know |

`opts.default = false` starts the whole feature off (Lightbound: its Judgement icon shows the same).

## Settings

| Key | Default | Meaning |
|---|---|---|
| `dots` | true (`opts.default`) | On or off |
| `dotPulse` | 3 | Pulse in the last seconds; 0 = off |
| `dotPoint` | below centre | Frame position (`<Addon>Dots`, movable) |
| `dotOthers` | true (`opts.default`) | Your mobs (since 92): a frame of its own, `<Addon>DotOthers`; since 93 with your target in it, framed |
| `dotOthersPoint` | right of `dotPoint` | Its position |
| `dotMinimizable` | false | Since 93: a right-click minimizes either frame into the dock only when this is on; off, a right-click does nothing, the clicks go through to the world, and a frame already minimized comes back |
| `dot_<key>` | true | One per entry or group |

An entry is known when `IsPlayerSpell` knows one of its IDs, or (since 93) when its name is found in the spellbook (`C_SpellBook`, checked out of combat on `SPELLS_CHANGED`); a `talent` gates it further. A debuff you don't know has no slot and no switch.

The options get a page **DoTs** (`ns.DotWatchOptions`, called by Options.lua): the feature, the pulse, your other mobs, **Can be minimized**, then a switch per debuff, two to a row (since 93), only for the ones you know (placed again whenever the page shows).

## How it draws

- **Bars:** one row per debuff with a dim icon and background. The game's aura button sits over the icon, and the bar inside it fills the row while the debuff is up; a debuff you haven't put on stays a dim slot. The seconds are written by the game into our text with `SetDurationText` (since 83; a refused binding leaves the bar without a number, `/dots` says `seconds false`).
- **One look** (since 93): bars. The timelines across and up (86-91) are gone; a saved `dotLook` is ignored and nothing of them is built. The game writes the debuff's icon into ours with `SetIcon`, so a group shows the curse actually on the target even in combat (since 84; `/dots` reports `iconErr` if refused).
- **Showing:** in combat with a hostile living target (a hidden answer counts as yes), and while frames are unlocked. In combat the frame shows and hides by alpha: the game's containers inside it may hold hidden values.
- **Pulse:** "seconds left < N" is a comparison Lua can't make on a hidden value, so the pulse is timed from your own cast (`UNIT_SPELLCAST_SUCCEEDED`, per target GUID when readable). It only pulses while the game shows that debuff's button on the target (a child frame's OnShow/OnHide inside the button: the game's buttons take no script hooks).

## Your mobs (since 92; the target in it since 93)

A frame of its own (`<Addon>DotOthers`, setting `dotOthers`): a block per mob you put a DoT on, your current target included. The target's block has a thin coloured frame and its name lit; the game-drawn target slots stay as they are. Each block: the mob's name, its raid mark and "focus" when the game says, and a bar per DoT counted from your own cast (`UNIT_SPELLCAST_SENT` names where it went, `UNIT_SPELLCAST_SUCCEEDED` says it landed) with the learned duration, soonest first. Plain frames of ours, so they update freely in combat. A mob goes when it is seen dead (target, mouseover, focus, a nameplate), when its last timer runs out, and when the fight ends. At most six blocks, oldest first; your target always has one of them. A long name is cut before the mark and "focus" (no wrapping), a DoT's name before its seconds, and the frame is as tall as its blocks. Same behaviour as DoTimerForever's (read for behaviour only, no code taken).

A mob is keyed (since 93; in 92 only a readable GUID counted, and every other cast was dropped as `"?"` without a word):

- by its **GUID** when readable;
- else by its **nameplate**: `UnitIsUnit(unit, "nameplateN")` still answers where Forever hides the GUID (instances, maybe open-world combat). Each appearance of a token gets a fresh key (`NAME_PLATE_UNIT_ADDED`/`REMOVED`), so a reused `nameplateN` is a new mob; a removed plate unlinks its key and that mob's bars just run out (seen dead as it goes: dropped). The target's and the focus's plates are found with `UnitIsUnit` and cached until the target, the focus, the plates or the combat state change.

A mob keeps every key it was seen under (the GUID read at the pull and its plate in the fight): a cast sent at a readable GUID that lands once the plate is there is filed under both, and a mob a nameplate shows by its readable GUID learns that plate too. When the game hides where a cast went (a hidden destination name) while a mouseover or focus is another mob, that mob may have got it: the pulse still counts it on the target, the mobs frame leaves it out (noted in `/<slash> dots`). With neither key, it can't be listed: the cast is noted in `/<slash> dots`, and once a session the player is told to turn on enemy nameplates. There is no switch for this "instance mode" (DoTimerForever has one, off by default): the plate keys only come into play where the GUID is hidden, and there nothing could be listed without them; their one cost, a block that stops being followed when its plate leaves the screen, is the best a hidden GUID allows.

Names and raid marks may be hidden: they are stored as values and shown (`SetText`, a mark through `format`, wrapped in `pcall`), never tested, compared or used as a table key. Every other test checks secrecy first.

## Rules for this file

- Lua never compares, tests or does arithmetic on a value that may be secret.
- Never `SetShown` the containers once their buttons exist; errors inside `initializeFrame` are swallowed by the game (kept in `initErr`).
- The frame holds the game's containers, so it sets `fadeOnly`: minimizing it in combat fades it, and it hides when the fight ends (Card.lua, since 83). Mouse changes and in-combat re-layouts are wrapped in `pcall`; a container the client refuses to point at a new target is marked `off` and tried again on the next look (since 83).
- Built out of combat only; a `/reload` in combat waits. No `AuraContainer`: `ns.dotWatchNative == false`, the frame never shows.

## Probe

`/<slash> dots` prints, per slot: whether its container was set up, the filter, whether the game shows it (`up`), whether you know it, how many IDs it holds, whether the game handed over a button, and the last cast; then `nativeErr`, `filterErr` and `initErr` when set. Since 93 also a line for the mobs frame (on or off, how many mobs, whether the frames can be minimized, and whether the target's GUID and name are readable or hidden right now and which nameplate is the target's), your last spell that isn't one of the DoTs (an ID mismatch shows there), and the last 8 DoT casts with why each was kept ("kept, known by GUID / nameplate"), left out of the mobs frame ("the game hides which mob it is") or dropped ("no target", "the mouseover has the target's name", "a cast with a hidden spell ID").
