---
title: Stats
parent: API reference
nav_order: 23
description: A panel beside the character sheet with the stats each spec gears for (Stats.lua).
---

# Stats
{: .no_toc }

`Stats.lua` (MINOR 94): a small panel on the right of the character sheet with the stats the player's class and spec gear for. It shows and hides with the sheet and is never empty the first time it opens: the class addon names the rows per spec, and LibBound picks the spec from the talent points. Every Bound addon gets it from `NewAddon`; `stats = false` turns it off.

## Presets

A class addon calls `ns.StatPresets` once, from any file after `Core.lua` (the Bound addons have a `Stats.lua`):

```lua
ns.StatPresets({
	{ key = "arcane", name = "Arcane", tree = 1, rows = { "spellhit", "spArcane", "scrit", "int" } },
	{ key = "fire", name = "Fire", tree = 2, rows = { "spellhit", "spFire", "scrit", "int" } },
	{ key = "frost", name = "Frost", tree = 3, default = true, rows = { "spellhit", "spFrost", "scrit", "int" } },
})
```

| Field | | |
| --- | --- | --- |
| `key` | string | Saved with the player's own ticks (`statsRows[key]`) and as `statsSpec`: don't rename it. |
| `name` | string | On the panel and in the Spec choice. |
| `tree` | 1 to 3 | The talent tree, in the game's order, this preset is picked for. |
| `when` | function, optional | Several presets may share a tree: the first whose `when()` is true wins, else the first without one. Dreambound's Bear preset is the Feral tree while in Bear Form. |
| `default` | boolean, optional | Used while no talent point is spent or the talents can't be read. Without one: the first preset. |
| `rows` | list of row ids | In display order. |

Without presets the panel shows Stamina, Strength, Agility, Intellect, Spirit and Armor.

## Which spec

`lib.StatTreePoints()` returns the points spent per tree (`{ 31, 0, 20 }`) or nil. On Forever the class's three talent trees are trait groups of one trait tree: `C_ClassTalents.GetActiveConfigID`, `C_Traits.GetConfigInfo(id).treeIDs[1]`, `C_Traits.GetGroupDisplayInfoByTreeID` (sorted by `orderIndex`) and `C_Traits.GetGroupCurrencyInfo` (`currencyInfos[1].spent`). The tree with the most points wins, the first on a tie. The player can pick a preset by hand (`statsSpec`).

## Rows

`lib.STAT_ROWS`, in options-page order. Each entry: `id`, `label`, `read(db)` returning the text (and `true` when a cap is reached), optional `tip`.

| id | Shows | From |
| --- | --- | --- |
| `str` `agi` `sta` `int` `spi` | the attribute | `UnitStat("player", 1..5)`, the effective value |
| `ap`, `rap` | attack power, ranged attack power | `UnitAttackPower`, `UnitRangedAttackPower` (base + buffs) |
| `hit`, `rhit`, `spellhit` | `5.0% / 8%` | `GetCombatRatingBonus(CR_HIT_*)` plus `GetHitModifier` / `GetRangedHitModifier` / `GetSpellHitModifier`; the cap is `statsHitCap` or `statsSpellHitCap` |
| `crit`, `rcrit`, `scrit` | `12.3%` | `GetCritChance`, `GetRangedCritChance`, `GetSpellCritChance` (the best school) |
| `expertise` | `8 (2.0%)` | `GetExpertise`, `GetExpertisePercent` |
| `sp` | spell power, the best school | `GetSpellBonusDamage(2..7)` |
| `spHoly` `spFire` `spNature` `spFrost` `spShadow` `spArcane` | one school | `GetSpellBonusDamage(school)` |
| `heal` | healing | `GetSpellBonusHealing` |
| `mp5` | mana per 5 s while casting | `GetManaRegen` (second value) times 5 |
| `pierce` | Spell Piercing | `GetSpellPenetration` |
| `armor` | armor | `UnitArmor` |
| `def` | `312 / 440` | `UnitDefenseSkill` (base + modifier) against `lib.STAT_DEFENSE_CAP` |
| `dodge` `parry` `block` | `5.5%` | `GetDodgeChance`, `GetParryChance`, `GetBlockChance` |

A hit or defense value at its cap is drawn green. Every read goes through `pcall`; a value the game hides (a secret value) keeps the last one read, or `?`. There is no weapon skill row yet: `GetSkillLineInfo` is gone, and `C_SkillInfo.GetSkillLineInfoByID` (which may give it) has not been probed in game. Haste is left out: it is almost absent on Forever's gear.

The shown rows: the preset's, in its order, minus the ones the player ticked off, then the ones ticked on top of it in `lib.STAT_ROWS` order. With every row off the panel says so instead of showing an empty box.

## The panel

`<Addon>Stats`, a boxed frame in the active skin (`UI.Box`, `UI.FrameTitle`), 206 px wide, a line per row. It hangs on `CharacterFrame`'s top right corner and follows it (`HookScript` on `OnShow` and `OnHide`). While it shows, the values are read twice a second in its `OnUpdate`; no events are registered.

It is a movable frame (`statsPoint`): unlocked it shows without the sheet, and can be dragged anywhere and scaled with the wheel. Dragged off the sheet it stays where it was put, still showing only with the sheet; **Reset positions** hangs it back on (the saved point equal to the default means "on the sheet").

**The master switch** is `stats` (the first row of the page, `/<cmd> stats`). While it is off nothing is built, hooked or updated. A hook set earlier in the session stays on the sheet (hooks can't be removed) but does nothing.

## Settings

| Key | Default | |
| --- | --- | --- |
| `stats` | `true` | the master switch |
| `statsSpec` | `"auto"` | `"auto"` or a preset `key` |
| `statsHitCap` | `8` | melee and ranged hit cap, in % (the page offers 8 and 9) |
| `statsSpellHitCap` | `17` | spell hit cap, in % (the page offers 16 and 17) |
| `statsRows` | `{}` | `{ [preset key] = { [row id] = true/false } }`: only what the player changed |
| `statsPoint` | on the sheet | the panel's place |

The **Stats** options page (after Camp): the master switch, the two caps, the Spec choice (Auto and the presets) and a switch per row, for the spec in use. The page fixes the spec it shows at each sync, so a switch always writes to the spec whose ticks it shows; while it is open it looks twice a second whether the spec in use changed (talents, Bear Form) and syncs.

## Functions

| | |
| --- | --- |
| `ns.StatPresets(list)` | the class's presets |
| `ns.StatsPreset()` | the preset in use, and `true` when it was picked by the talents |
| `ns.StatsLines()` | what the panel shows: `{ { id, label, value, capped, tip } }` |
| `ns.StatsAttach()` | hooks `CharacterFrame`; true when it was there. Run at login; when the frame is missing it tries again as addons load |
| `ns.StatsOptions(page, UI)` | fills the options page |
| `lib.StatTreePoints()` | points per talent tree, or nil |

## Testing

`tests/stats.lua` (synced to `Libs/LibBound/tests/` beside `layout.lua`) fakes the stat API, the talent trees and `CharacterFrame`, and holds the checks every addon runs: `S.Fake()`, `S.Trees({ 0, 31, 20 })`, `S.Open()`, `S.Run(ns, cases)` and `S.Off(ns)`. See an addon's `tests/stats.scenario.lua`.
