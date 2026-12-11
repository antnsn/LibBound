---
title: Cleanse
parent: API reference
nav_order: 17
description: A grid (or list) of the group showing who has a debuff the class can remove, a click per spell and a mouseover key each (Cleanse.lua).
---

# Cleanse
{: .no_toc }

`Cleanse.lua`: the group as a grid of small cells, like Decursive, or as a list. A cell lights up when its player has a debuff the class can remove. Click a cell to cast, or use a mouseover key per spell. It was moved here from Lightbound, with the same settings (`cl*`), so a paladin's settings carry over. Lightbound (Cleanse), Spiritbound (Dispel), Dreambound (Cure), Chronobound (Decurse) and Stormbound (Cure) use it.

1. TOC
{:toc}

## Turning it on

Call it from one of the addon's files:

```lua
Bound.InstallCleanse(ns, {
	title = "Dispel",
	buttons = {
		{ list = { 527, 988 }, types = { Magic = true } },   -- left click, key clKey
		{ list = { 528, 552 }, types = { Disease = true } }, -- right click, key clKey2
	},
	page = false, -- optional: put ns.CleansePage into ns.optionPages yourself
})
```

| Field | What it is |
| --- | --- |
| `title` | The frame title and the options page title. Default `Cleanse`. |
| `buttons` | Up to three spells: left click, right click, middle click, each with a key (`clKey`, `clKey2`, `clKey3`). |
| `buttons[i].list` | Spell IDs, lowest first. The best one known (`ns.BestRank`) is cast, by name, so a later spell in the list (Abolish Disease after Cure Disease) replaces an earlier one. |
| `buttons[i].types` | The dispel types it removes: `Magic`, `Curse`, `Disease`, `Poison`. Or one set per entry of `list`, e.g. Purify then Cleanse. |
| `page` | Without it, the page goes into `ns.optionPages` when this is called, so the file's place in the `.toc` is the page's place. With `false` it is `ns.CleansePage`. |

The frame appears once one of the spells is known. `/<slash> ignore <debuff>` (and `/<slash>ignore`) toggles a debuff the frame leaves alone.

**Secret auras** (since 70): while `C_Secrets.ShouldAurasBeSecret()` is true (in combat, and all the time in a battleground) the Lua scan reads nothing (reading would only throw), and the quiet grid stays up out of combat too: only its native cells can show who has a debuff then. The list, the tooltips and the sound know nothing in that state.

**Order** (since 72): in a raid your own group comes first, then the groups after it, wrapping round (as Decursive does); cells are 3 px apart.

**Rows** (since 73): before each layout the cells' anchors are cleared. The group header adds anchors but never removes old ones, so a change of cells per row (or the first layout after the cells were pre-created) made the rows step down like a staircase.

**Out of range** (since 74): the cell fades to 0.2 (was 0.4). Out of combat a click on it does nothing: a secure wrapper on the cell's OnClick drops the click while the cell has the attribute `lb-oor` and you are not in combat (`[combat]` through SecureCmdOptionParse). The attribute is set out of combat, only when the range changes. In combat every click goes through and the cell only dims.

**Clicks cast on the member** (since 74): each mouse button is a macro, `/cast [@<unit>,help,nodead] <spell>` (as Decursive does on Forever); type `spell` with a `unit` attribute cast on the player instead. Grid cells keep `/cast [@mouseover,...]` as the default and the click guard writes the cell's current unit into `macrotext<n>` just before each click (a header may reassign units in combat). `lb-spell<n>` holds the spell names. An invalid unit casts nothing.

**Class outline** (since 75): every grid cell has an outline just outside it in the member's class colour (`cell.me`), as Decursive does; 2 px on your own cell, 1 px on the others. The "best" border stays inside.

**Since 76:** outlines are 3 px on your own cell and 2 px on the others, and cells are 6 px apart (was 3). `clBox = false` (option "Background and border") hides the frame's background and border in both layouts; unlocked frames still show it so they can be placed.

**Cells per row** (`clPerRow`) widens in a big group so the grid stays at most five rows high (since 69): past five rows it goes to whole groups of five, at most ten a row, so a 40-player raid is four rows of ten.

`/<slash> cleanse` (since 68) prints what the frame sees: the spells and types, every cell's unit and click attributes, whether its native aura display took, and each group member's debuffs as the client reports them, then saves the lines to `clProbe` for a bug report. It reads only.

## Per class

| Class | Left | Right |
| --- | --- | --- |
| Paladin (Lightbound) | Purify 1152 (Poison, Disease), then Cleanse 4987 (and Magic) | |
| Priest (Spiritbound) | Dispel Magic 527, 988 (Magic) | Cure Disease 528, then Abolish Disease 552 (Disease) |
| Druid (Dreambound) | Remove Curse 2782 (Curse) | Cure Poison 8946, then Abolish Poison 2893 (Poison) |
| Mage (Chronobound) | Remove Lesser Curse 475 (Curse) | |
| Shaman (Stormbound) | Cure Poison 526 (Poison) | Cure Disease 2870 (Disease) |

Spell IDs are Classic's: check them on Forever.

## How it works

- **Grid:** two SecureGroupHeaders (players and pets) create the cells and give them their unit, in combat too, so joins, leaves and raid moves never leave a cell on the wrong person. Every cell gets `type1`/`spell1`, `type2`/`spell2`, and so on. A click casts on the cell's unit whether or not it is lit, because in combat the addon may not see what the game hides.
- **Debuff look:** each cell carries a native AuraContainer filtered to the class's dispel types. Blizzard draws the colour, icon and stacks, so it keeps working while aura data is secret. Lua paints only what stays readable: names, range and dead alpha, and the "most debuffs" border. If AuraContainer is missing, the cells fall back to the Lua scan.
- **List:** rows are mapped out of combat, afflicted players first. The mapping is frozen in combat.
- **Keys:** `/cast [@mouseover,help,nodead][help,nodead] <spell>` on hidden secure buttons named `<Addon>CleanseKeyButton`, `<Addon>CleanseKeyButton2` and so on, as override bindings.
- **Layout** changes wait for the end of combat.
- **The page** has no room to spare: pages don't scroll, and two keys plus the ignore list just fit. The scenarios check `page.cleanseBottom` against the page height.

## Settings

`lib.CLEANSE_DEFAULTS`, added to the addon's defaults where it has none: `clEnabled`, `clSolo`, `clSound`, `clRows`, `clPets`, `clIgnore`, `clMode` (`Grid`/`List`), `clPerRow`, `clCell`, `clNames`, `clRange`, `clPoint`. The keys `clKey`, `clKey2` and `clKey3` default to none. `clIgnoreIDs` is learned: it holds the spell IDs of ignored debuffs, for the native cells' filter.

## Only when needed (MINOR 44)

`clQuiet` (default on): the frame shows only in combat, or out of combat when the scan finds someone with a debuff you can remove. Out of combat it hides; a secure state driver (`[combat] show; hide`) shows it when a fight starts, since Lua can't show secure frames in combat. A hidden grid is shown unseen for a moment after roster or setting changes so the frame fits it before a fight.
