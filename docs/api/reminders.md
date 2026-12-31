---
title: Reminders
parent: API reference
nav_order: 24
description: Show when (always, only in a group, hide in raid) and the warning time per reminder; ns.AddReminder and ns.ShowWhen (Reminders.lua).
---

# Reminders
{: .no_toc }

`Reminders.lua`: every buff reminder gets the choice **Show when**, on a shared options page **Reminders**. `NewAddon` installs it. Since LibBound 98.

1. TOC
{:toc}

## The choice

The setting is `ns.db[key .. "When"]`:

| Value | On the page | Shows |
| --- | --- | --- |
| `"always"` | Always | Everywhere. The default. |
| `"group"` | Only in a group | In a party or raid. |
| `"noraid"` | Hide in raid | Alone and in a party. |

While the choice says no, a reminder is quiet: no card, no warning, no "is gone", no cast by the [buff key](buff-key.html), out of combat or in it. Joining or leaving a group, or a party becoming a raid, runs `Update` on every module at once. In a fight the buff key keeps what it had when the fight started.

An answer the game hides (`IsInGroup`, `IsInRaid` secret or failing) counts as yes: the reminder shows.

## Buff timers

[`ns.MakeBuffTimer`](buff-timers.html) adds its own row and obeys the choice: an addon does nothing. For a [group buff](buff-key.html#nsgroupbuffs) give the entry the timer's `key` too, so the key leaves the others out as well.

`warnTime = { min = 0.5, max = 5, step = 0.5 }` in the timer's config adds a **Warn with time left** slider for `<key>Minutes`, in minutes. Leave it out when the addon has a slider for that setting on a page of its own. A saved value outside the range moves to its nearest end, one between two steps to the nearest step.

## ns.AddReminder

```lua
ns.AddReminder(key, label, opts)
```

A row for a card that is not a buff timer. Call it from the file that makes the card, before the settings load; ask `ns.ShowWhen(key)` where the card decides to show.

| `opts` | What it is |
| --- | --- |
| `get`, `set`, `choices` | A row on a setting of the addon's own instead of `<key>When`. `choices` is the list of values it offers. |
| `shared` | List it after the addon's own rows (LibBound's Well-Rested, Well Fed and Camp Benefits). |
| `warnTime` | As above. |

Stormbound's weapon imbue:

```lua
ns.AddReminder("imbue", "Weapon imbue")
-- in Update, and in its ns.combatBuffs function
if ns.db.imbue and ns.ShowWhen("imbue") and spell and HasWeapon() then
```

Lightbound's Righteous Fury only warns in a group, so it offers two choices on its old setting:

```lua
ns.AddReminder("rf", "Righteous Fury", { choices = { "group", "noraid" },
	get = function() return ns.db.raid and "group" or "noraid" end,
	set = function(v) ns.db.raid = v == "group" end })
```

## ns.ShowWhen

```lua
ns.ShowWhen(key) -- true or false
```

## The page

`ns.RemindersPage(UI)` is called by [`InstallOptions`](options.html), after the addon's pages and before Extras. One row per reminder, the addon's own first. The sliders sit below the rows, or on a page of their own, **Warning time**, when they don't fit (pages don't scroll).

## Testing

`tests/reminders.lua` is a helper for wowbench scenarios, synced into `Libs/LibBound/tests/`: `R.Card` checks a card and the buff key under each choice alone, in a party and in a raid; `R.Rows` and `R.Sliders` check the page.
