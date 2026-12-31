---
title: Buff key
parent: API reference
nav_order: 9
description: One key that casts what a card asks for, then group buffs; ns.groupBuffs (BuffKey.lua).
---

# Buff key
{: .no_toc }

`BuffKey.lua`: one key, set on the Extras page, that casts the next thing needed, out of combat. `NewAddon` installs it (`lib.InstallBuffKey(ns)`).

1. TOC
{:toc}

{: .note }
LibBound 19 and later: `buffKey = false` in the NewAddon config turns the shared buff key off. For an addon with its own buff key, like Lightbound.

The header comment:

```lua
-- LibBound buff key: one key (set on the Extras page) that casts the next thing needed, out of
-- combat. First the top card that has something to cast (your own buffs, a pet to call, water to
-- conjure: what each card's click would do), then a group buff (ns.groupBuffs) on the next party
-- or raid member in range who is missing it or about to lose it.
-- The rule for cards: a shown cast overlay means "cast this now" (buff timers offer the cast only
-- when the buff is gone or about to run out). A card that stays clickable while all is well
-- would be cast again and again: don't give the buff key such a card.
-- A secure button named <Addon>BuffKey holds the macro; Lua rewrites it out of combat only (twice
-- a second, and when the group or its buffs change), and the key is an override binding on it.
--   ns.groupBuffs[#ns.groupBuffs + 1] = { list = { spell IDs, lowest rank first },
--     names = function() return { aura names that count, e.g. the Prayer version } end,
--     enabled = function() return true end }  -- optional
```

## What a press casts

Each press casts one spell, the first that applies:

1. **A card.** The first shown [cast overlay](overlays.html) in `ns.overlays` (creation order): the key runs that overlay's `macrotext`, the same as clicking the card.
2. **A group buff.** For each entry of `ns.groupBuffs` in order: the highest known rank of `list`, on the first group member who can get it and is missing it.

3. **The idle cast** (LibBound 59 and later). When neither applies and the addon set `ns.buffKeyIdle`, the macro text it returns. Packbound uses it to swap between Aspect of the Cheetah (or the Pack) and the hunter's fighting aspect. Return `nil` or `""` for nothing.

### In combat

**In combat** (LibBound 97 and later) the key casts the player's own buffs on the player, one per press. The secure button can't be changed in a fight, so the list is made out of combat (twice a second) and put on the button as one macro:

```
/castsequence [@player] reset=combat Inner Fire, Power Word: Fortitude, Divine Spirit
```

With one buff it is `/cast [@player] Inner Fire`.

- **What is in it:** every [buff timer](buff-timers.html) with a `cast` that is turned on (`ns.db[key]`) and learned (`active`), unless its config says `combat = false`. Plus what the functions in `ns.combatBuffs` return, for a cast that is not a buff timer: `function() return spellName, wanted, own end` (`nil` for none now).
- **Order:** first the buffs that were missing or inside their warning time when last seen out of combat (`wanted`), then the ones that only go on the player (`own`: a timer without `keyIDs`), then the rest. Within each, the order the timers were made.
- **`[@player]`** keeps a buff that can go on others off the target.
- **`ns.buffKeyCombatIf`** (optional): one more macro condition next to `@player`. Dreambound sets `"noform"` (`[@player,noform]`), so a press in bear or cat form does nothing instead of leaving the form.
- **`reset=combat`:** the sequence starts again when the fight ends. After its last spell it starts again too.
- **A refused cast does not move the sequence on.** `/castsequence` only steps when the cast goes through. Not enough mana or rage, or "a more powerful spell is already active", leaves it on that spell for the next press. The order above puts the buffs you lack first for that reason.
- **Length:** buffs that would take the macro past 255 characters are left out.

The buff's card goes when the cast lands: see `castIDs` and `keyIDs` in [buff timers](buff-timers.html). `ns.buffKeyCastAt` is `GetTime()` of the last cast a press in combat sent: `UNIT_SPELLCAST_SENT` within 0.2 seconds of the press. A press the game refuses on the spot (global cooldown, not enough mana) sends nothing, and a cast that fails after it was sent clears it, so a cast by hand after a failed press is not taken for the key's.

`ns.buffKeyCombat` (LibBound 59 and later) replaces all of this while it returns a macro: a function, read out of combat. Packbound returns `/cast !Aspect of the Hawk` (its fighting aspect; the `!` keeps a press from turning it off). It must be safe to press again and again. When it returns `nil` or `""`, the buffs above are used.

When nothing applies, a press prints `nothing to buff right now.`

### The rule for cards

{: .warning }
A shown overlay means "cast now". Only sync a spell into an overlay while the cast is needed. A card that stays clickable while all is well would be cast again on every press: don't give the buff key such a card.

Buff timers keep the rule on their own: their overlay shows only when the buff is gone or about to run out.

### Group members

- In a raid: `raid1` to `raidN`. In a party: `party1` to `party(N-1)`. The player is skipped (the cards cover them).
- A member counts as reachable when they exist, are connected, alive, friendly, visible and in range of the spell (`C_Spell.IsSpellInRange`, else `UnitInRange`).
- A member has the buff when one of the `names` is on them with more than 60 seconds left (or no expiry). Less than a minute left counts as missing.
- When some of a member's buffs can't be read (hidden from addons), the member counts as buffed and is skipped, rather than nag.
- The cast is `/cast [nocombat,@<unit>] <spell>`.

## ns.groupBuffs

```lua
ns.groupBuffs[#ns.groupBuffs + 1] = {
	list = { --[[ spell IDs, lowest rank first ]] },
	names = function() return { --[[ aura names that count ]] } end, -- optional
	enabled = function() return true end,                          -- optional
}
```

| Field | What it is |
| --- | --- |
| `list` | Rank list. The key casts `ns.BestRank(list)`; an entry with no known rank is skipped. |
| `names` | Optional. Aura names that count as having the buff, e.g. the group version. The spell's own name always counts. |
| `enabled` | Optional. Return false to skip the entry, e.g. while the player turned that buff's card off. |
| `key` | Optional, since 98. The reminder this buff belongs to: the entry is skipped while its [Show when](reminders.html) choice says no. |
| `slot` | Optional. The entry's [assignment](assign.html) slot: the first rank's spell ID (1243 Fortitude, 14752 Divine Spirit, 976 Shadow Protection, 1126 Mark of the Wild, 1459 Arcane Intellect). While another live caster in the group owns it, the key, the Prayer and the group card leave it out. While you own it, it is on even when `enabled` or its Show when choice says no. Setting it starts the shared assignments and adds the "Group" options page with their rows. |

`ns.groupBuffs` exists after `NewAddon`. Dreambound:

```lua
ns.groupBuffs[#ns.groupBuffs + 1] = { list = b.list,
	names = function() return Names(b) end, -- Mark of the Wild and Gift of the Wild
	enabled = function() return ns.db[b.key] ~= false end }
```

## The key and the button

- The key is `ns.db.buffKey`, a combo like `SHIFT-F` from the [KeyButton](options.html#uikeybutton) on the Extras page. `nil`: no key.
- The secure button is `<Addon>BuffKey` (`SecureActionButtonTemplate, SecureHandlerStateTemplate`, `type = "macro"`).
- The key is an override binding on the button (`SetOverrideBindingClick`), on top of the player's normal bindings. Clearing the key gives the old binding back.
- The macro is rewritten out of combat only: every 0.5 seconds and on `GROUP_ROSTER_UPDATE`, `PLAYER_REGEN_ENABLED` and `PLAYER_ENTERING_WORLD`.
- In combat a state driver sets the button's `type` to `none`, so the key casts nothing (a card's macro may have no `[nocombat]`). It goes back to `macro` after the fight.

### ns.BindBuffKey

```lua
ns.BindBuffKey()
```

Binds `ns.db.buffKey` to the button again, or clears the binding. In combat it waits until the fight ends. The Extras page calls it when the key changes.
