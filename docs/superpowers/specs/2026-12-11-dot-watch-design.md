# DoT watch: your debuffs on the target, with timers (LibBound)

Date: 2026-12-11. Status: design, waiting for the maintainer's approval.

## Intent

Classes that keep debuffs up on an enemy (DoTs, curses, stings, Sunder, Judgements) want to see how
long each of their debuffs has left on what they are hitting, also in dungeons and raids. The
maintainer asked for it for priests and warlocks first, then "multiple classes incl paladin", so it
goes in LibBound like the Cleanse grid and every Bound addon that lists debuffs gets it.

## Goals

- Your own debuffs on your **current hostile target**, each with its time left, in combat, also in
  instances where addons cannot read the target's auras.
- Three looks, chosen per addon in the options:
  1. **Bars**: one dedicated bar per debuff, fixed order, icon + name + seconds.
  2. **Timeline, horizontal**: one strip, 0 s ("now") on the left to 30 s on the right; each debuff's
     icon sits at its time left and slides toward now.
  3. **Timeline, vertical**: the same strip standing up, now at the bottom.
- In combat a debuff you haven't put on the target shows as a **dim empty slot** (bars) or a dim
  icon parked at "now"-side outside the strip (timelines): that is the reminder.
- A debuff **pulses** near the end (default: last 3 s, adjustable 0-10, 0 = off).
- Every Bound addon with debuffs gets a list; each debuff has its own switch.

## Non-goals

- Several mobs at once (DoTimer Forever does that; the maintainer chose our single-target design).
- Damage estimates, tick marks, mob health, channel bars (Drain Life, Mind Flay).
- Other players' debuffs on the target.
- Chronobound (a mage has hardly any debuffs of its own) in this version.

## Anti-goals

- **Lua must never compare, test or do arithmetic on a hidden (secret) value.** A green wowbench run
  doesn't prove this; read the code for it.
- No code or data copied from DoTimer Forever (no licence = all rights reserved) or ForeverAuras
  (GPL; LibBound is MIT). Only the fact that the client APIs below exist and behave this way is used.
- Nothing shown out of combat (except while frames are unlocked), so it never nags while questing
  between pulls.

## Constraints (verified facts)

- In a dungeon fight `C_UnitAuras.GetAuraDataByIndex("target", i, "HARMFUL")` errors with
  "Auras cannot be accessed when secret while tainted" (maintainer's `/bk auras target debuffs`,
  2026-12-11). Direct reads only work in the open world / out of combat.
- The client's `AuraContainer` (`CustomAuraContainerTemplate`) draws auras an addon can't read.
  LibBound already uses it for the player (ProcWatch.lua: `AddAuraSlot(key, "HELPFUL", {
  candidateFilters = { includeSpellIDs = {...} }, initializeFrame = fn })`, `SetUnit("player")`).
  ForeverAuras uses the same container on `SetUnit("target")` with `"HARMFUL"`, and binds a
  StatusBar to the aura's timer with `button:SetDurationBar(bar, { direction =
  Enum.StatusBarTimerDirection.RemainingTime })`; the game drains the bar itself. Unchanging the
  unit: disable the container, `SetUnit`, enable again.
- ProcWatch's hard-won rules hold: the game's aura buttons take no script hooks (put a child frame of
  our own inside for OnShow); don't call `SetShown` on the container once its buttons hold secrets;
  errors inside `initializeFrame` are swallowed (set a flag, print it from the probe command); build
  only out of combat.
- Filter for "only mine": `"HARMFUL|PLAYER"` (to be confirmed by the probe; if refused, `"HARMFUL"`
  plus `includeSpellIDs` of our own spells is the fallback, which may also catch another player's
  identical debuff).
- Spell IDs and durations in our addons are Classic values until checked in game (Forever's spells
  differ: Hexes, Banes, reworked paladin). Every rank needs its spell ID in `includeSpellIDs`.

## Approaches considered

1. **Read the target's auras in Lua** (Lightbound's Judgement icon). Exact, simple, but blocked in
   instance combat: not enough alone.
2. **Count from your own casts** (DoTimer's way). Works everywhere, but estimates; misses resists,
   dispels, other sources refreshing it.
3. **The game's AuraContainer on the target** draws the real timer, also in instances.

**Chosen: 3 as the source of truth, 1 and 2 only for what 3 can't give.** The bars and both
timelines are drawn by the game (3). The pulse needs "seconds left < threshold", a comparison Lua
can't make on a hidden value, so it is timed from your own cast (2), refreshed by readable aura data
(1) when there is some. **It only pulses while the game shows that debuff's button on the current
target** (a child frame's OnShow/OnHide inside the button, the ProcWatch trick), so it never pulses
for a debuff that isn't there. Cast times are kept per target GUID when the GUID is readable; when
it is secret, per spell (after a target switch the pulse may then come early or late, never for a
missing debuff). If the probe shows the game can't draw seconds on the button (native countdown),
the bars drain without a number; no Lua formatting of hidden time. (Builder's calls.) The maintainer picked this (2026-12-11).

## How the timelines work without maths

For each debuff a StatusBar (hidden fill) is bound with `SetDurationBar`. Its length on screen is
`duration / 30 s` of the strip (e.g. Corruption 18 s = 18/30), starting at "now". The icon is
anchored to the end of the bar's fill texture (`GetStatusBarTexture()`), so as the game drains the
bar the icon slides toward now. Vertical: the same with `SetOrientation("VERTICAL")`, anchored to
the fill's top. The duration comes from the addon's list (per rank where known); talents can make it
a little off, which only shifts the icon, never the "is it up" truth. Two icons at the same spot
overlap; the builder may stagger them by a few pixels.

**Debuffs longer than 30 s** (curses, Hunter's Mark, Sunder, Faerie Fire): the bar is **not capped**
(capping would make the game drain it at the wrong speed). It keeps its true length and is clipped
to the strip, so the sliding icon is out of sight until it enters the 30 s range. Meanwhile a small
static icon sits just past the far end of the strip, shown by the game's aura button (so with no
hidden value read): "up, more than the strip". When the sliding icon enters the strip both show
for the rest; acceptable. (Builder's call.)

## The design as decided

- New file `LibBound/DotWatch.lua`, loaded before `BuffTimer.lua`; bump MINOR; header comment with
  the contract; `docs/api/dots.md`.
- API: `Bound.InstallDotWatch(ns, list, opts)`:
  - `list` entries: `key`, `name`, `icon`, `ids` (every rank's spell ID), `duration` (seconds, or
    `{ [id] = seconds }` per rank), `castIDs` (optional, default `ids`), `talent` (optional:
    `IsPlayerSpell` gate), `default` (on/off, default on), `group` (optional, see below).
  - **One-at-a-time debuffs** (`group = "curse"`; warlock curses/Banes, hunter stings, the
    Judgements, the Faerie Fires): one slot per group. Its container slot's `includeSpellIDs` holds
    every member's IDs, so the game draws whichever of yours is up. The slot's icon and name are the
    member you cast last (default: the group's first entry until you cast one). The options switch
    the group as a whole. (Builder's call, 2026-12-11.)
  - `opts.default` (whole feature on/off for this addon; Lightbound passes false).
- Settings (per addon, in `SHARED_DEFAULTS` or registered by the install): `dots` (on), `dotLook`
  ("bars" | "timelineH" | "timelineV"), `dotPulse` (3), `dotPoint`, `dot_<key>` per debuff.
- One movable frame `<Addon>Dots` (`ns.MakeMovable`, so it also minimizes into the dock and shows
  while unlocked with sample timers).
- Shows only in combat with a hostile, living target (pcall the unit checks; a secret answer counts
  as "show"). Spells you don't know (`talent`/IsPlayerSpell) are left out and the rest close up.
- Options: a page **DoTs** in LibBound's Options.lua (like Procs): on/off, look, pulse seconds, one
  switch per debuff.
- `/<slash> dots` prints, per debuff: slot added or refused, filter used, initErr, whether the
  game has handed a button over, last cast seen. Saved for bug reports like `/<slash> cleanse`.
- Lists, one per addon. **IDs come from the player's spellbook at runtime** where the aura's ID is
  the cast's ID (look up every known rank by name via the C_SpellBook API), with Classic IDs as the
  fallback; durations are Classic values. Both ship as placeholders and are checked in game per
  addon (one bead each); a wrong ID shows up in `/<slash> dots` as "never seen". Forever's own spells
  (names known to exist on Forever, from public game data): Bane of Agony, Curse of Exhaustion,
  Hex of Weakness, Vampiric Touch, Void Plague.
  - Felbound: Corruption, Immolate, Siphon Life; group "curse": Bane/Curse of Agony, Curse of the Elements, Recklessness, Weakness, Tongues, Exhaustion
  - Spiritbound: Shadow Word: Pain, Vampiric Touch, Devouring Plague, Void Plague, Hex of Weakness
  - Dreambound: Moonfire, Insect Swarm, Rake, Rip, Faerie Fire (+ Feral)
  - Packbound: Hunter's Mark; group "sting": Serpent, Viper, Scorpid Sting
  - Shadowbound: Rupture, Garrote, Expose Armor
  - Ragebound: Rend, Sunder Armor, Demoralizing Shout, Thunder Clap
  - Stormbound: Flame Shock
  - Lightbound: group "judgement": the Judgements (feature off by default: its Judgement icon already shows this)
- Tests: a wowbench scenario in Felbound (bars + both timelines, unlocked preview, hidden-value mood,
  out of combat hidden) and one in Lightbound (off by default). wowbench's stub may lack
  AuraContainer: the scenario then checks the graceful "no container" path (`ns.dotWatchNative ==
  false`), like ProcWatch.
- Beads: "Verify in game: DoT watch bars/timelines in a dungeon fight", and one per addon for the
  spell list.
- Rollout per the bound-addons skill: LibBound PR first, then one PR per addon (list + changelog +
  CURSEFORGE.md + docs page with a `{: .note }` that the warning pulse is timed from your casts).

## Left to the builder

- Sizes, colours, fonts, spacing (follow the skin; bars like the buff timer bars).
- How the 30 s scale is labelled (a few tick labels or none).
- Staggering overlapping timeline icons.
- Exact probe output format.
- Whether one container with one slot per debuff or one container per debuff works better (measure
  with the probe).
