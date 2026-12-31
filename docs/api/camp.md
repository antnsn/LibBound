---
title: Camp Benefits
parent: API reference
nav_order: 19
description: Forever's campfire buff - a timer, and which camp features it lacks (Camp.lua).
---

# Camp Benefits
{: .no_toc }

`Camp.lua` (MINOR 41): Forever's campfire buff, **Camp Benefits** (spell 1229741). Sitting or crafting by a campfire for a minute gives one aura; its tooltip has a line per camp feature around the fire (Camp Chair, First Aid Kit, ...). Every Bound addon gets it from `NewAddon`; `camp = false` turns it off.

## Two parts

- **The timer**: a buff timer with key `camp` (see [Buff timers](buff-timers.html)): warns before it runs out, says when it's gone.
- **The feature check**: when a new Camp Benefits shows up (out of combat, a second after `UNIT_AURA`), it reads the tooltip and prints the ticked features it lacks, once per aura (`Camp Benefits without: Camp Tent, Mana Well.`).

An upgraded feature counts as its basic one (a Greenhouse is an Incense Candle). Names are matched at the start of a tooltip line, in English and in the client's language (the recipe spell's name).

## Features

`lib.CAMP_FEATURES`, in page order: Camp Tent (rested XP), Camp Chair (crit), First Aid Kit (Stamina), Fish Bowl (all stats %), Incense Candle (Intellect), Mana Well (mana per 5 s), Sharpening Wheel (Strength), Lodestone (attack power), Enchanted Lute (armor, stats, resistances), Faction Banner (Spirit). Each entry: `key`, `label`, `what`, `names` = `{ recipe spell ID, English name }` for the basic feature and its upgrades.

Ticked by default: Camp Tent, Camp Chair, First Aid Kit and Fish Bowl for every class, plus what the class gains from (Mana Well and Incense Candle for casters and healers, Sharpening Wheel and Lodestone for warriors, Lodestone for rogues, Faction Banner for priests).

## Settings

| Key | Default | |
| --- | --- | --- |
| `camp`, `campMinutes`, `campSound`, `campIcon`, `campKeep`, `cpPoint` | on, 3, on, on, off | the timer (buff timer keys) |
| `campMissing` | `true` | the chat line |
| `campWhen` | `"always"` | when the card, the warning and the chat line may come ([Reminders](reminders.html), since 98) |
| `campWant` | per class | `{ [feature key] = true/false }` |

## Functions

| | |
| --- | --- |
| `ns.CampFeatures()` | `{ [key] = true }` for the current Camp Benefits and its instance key, or nil (none, combat, secret) |
| `ns.CampMissing()` | labels of the ticked features it lacks, or nil |
| `ns.CampOptions(page, UI)` | the settings as a section (the Camp page, or your own page with `campPage = false`) |
