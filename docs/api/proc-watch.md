---
title: Proc watch
parent: API reference
nav_order: 20
description: A buff shown while you have it, in combat too - drawn by the game through a native AuraContainer (ProcWatch.lua).
---

# Proc watch
{: .no_toc }

`ProcWatch.lua` (MINOR 45): a buff, usually a proc, shown while you have it, **in combat too**. Forever hides buffs from addons in combat, so Lua never reads it: a native `AuraContainer` (`Blizzard_AuraContainer`) takes the buff by spell ID and the game writes its icon, stacks and time left into the frame. The same technique as Lightbound's twist pips and SpellActivationOverlay.

## Install

```lua
Bound.InstallProcWatch(ns, {
	{ key = "maelstrom", spell = 408505, talent = 408498, name = "Maelstrom Weapon", icon = 136048, max = 5,
	  explain = "Your melee hits make your next Lightning Bolt faster.",
	  point = { "CENTER", "UIParent", "CENTER", 0, -120 } },
})
```

| Field | Meaning |
| --- | --- |
| `key` | Settings `<key>Watch` (on/off, default on) and `<key>Point` (frame position, default `point`). |
| `spell` | The buff's spell ID. |
| `talent` | Optional: the watch only shows when this spell is known (`IsPlayerSpell`, read out of combat). |
| `name`, `icon`, `explain` | The option switch's label and text; the icon shown while frames are unlocked. |
| `max` | Optional: pips under the icon that fill per stack, and a border that lights up at exactly `max` stacks. |

Call it from a file the addon loads before `Options.lua`; the frames are built at `Init`.

## What it draws

One movable frame per watch, `<Addon><Key>Watch`, 44 px:

- **Icon and swipe**: one container whose slot takes only this buff; the game sets the icon (`GetIcon`) and runs a cooldown swipe for its time left (`SetDurationCooldown`).
- **Pips** (with `max`): a second container; its status bar is the slot's application bar (`SetApplicationBar`, `maxApplications = max`), cut into `max` pieces.
- **Glow at max** (with `max`): a third container; its bar has `minApplications = maxApplications = max` and `StandardNoRangeFill`, so it only fills at exactly `max` stacks.

The containers are built out of combat only. If the client has none, the watches stay hidden and `ns.procWatchNative` is false. The frame is shown or hidden out of combat (watch on, talent known); in combat the game fills it in.

## Painted art

An entry with `art` shows pictures instead of the game's icon and pips (since LibBound 48):

```lua
art = {
  size = 64,
  stages = { ns.MEDIA .. "Proc1", ns.MEDIA .. "Proc2", ... },  -- stages[n]: shown at exactly n stacks
  loop = { file = ns.MEDIA .. "ProcLoop", cols = 16, rows = 8, frames = 96, duration = 4 },  -- at max
  explain = "...",  -- the text under the Painted switch
}
```

The game still picks what shows: each stage is its own aura container whose bar (min = max = n,
`StandardNoRangeFill`) has the picture as its fill, so it fills only at exactly n stacks. The loop is
the bar at `max`, with a `FlipBook` animation on its fill texture (a sheet of `cols` x `rows` cells,
`frames` used). Without a flipbook the first cell stays still. A `<key>Art` switch (on by default)
goes back to the icon and pips; a failed picture setup leaves the icon working.

**A buff without stacks** (no `max`; since LibBound 49): give it only a `loop`. It plays the whole
time the buff is up: the flipbook sits on the aura button itself, which the game shows and hides
with the buff. `still` is the picture shown while the frame is unlocked for moving (otherwise the
last stage):

```lua
art = {
  size = 64, still = ns.MEDIA .. "Proc",
  loop = { file = ns.MEDIA .. "ProcLoop", cols = 16, rows = 8, frames = 96, duration = 4 },
}
```

## Sound

A watch without `max` gets a **Sound when <name> comes** switch (`<key>Sound`, off by default; since
LibBound 49). The game shows the watch's button when it hands over the buff, and `OnShow` fires in
combat too, so the sound needs no hidden value. Shows that only come from the addon's own frames
appearing (login, `/unlock`, switching the look) are skipped: their `OnShow` hooks stamp the time,
and the button's sound is checked one frame later against that stamp. A watch with stacks gets no
sound: its button shows at the first stack, and the count stays hidden.

## Options

The options window gets a **Procs** page (after Extras) with one switch per watch, plus a **Painted** switch for a watch with art (`ns.ProcWatchOptions(page, UI)`). Since LibBound 46; in 45 it was a section on the Extras page, which ran out of room.

## Limits

- No Lua logic on the hidden values: no sound or card at N stacks; what you see is what the game draws.
- wowbench only runs `initializeFrame` once with a stand-in button; whether the game hides the button when the buff is gone is an in-game check.

## Bug reports (since 57)

`/<slash> procs` prints each watch: whether the native container was set up, whether the art is in
use and how many of its pictures the game has handed over, the Painted setting, the talent check,
and any error the setup hit (Blizzard runs our setup through `securecall`, which hides errors). A
picture handed over after the setup (when the buff first comes) switches the watch to the art then;
until that, the plain icon shows with the art waiting over it.
