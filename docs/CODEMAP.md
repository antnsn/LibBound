# LibBound: code map

Made by LibBound's `tools/codemap.py`; don't edit. Refresh: `python3 tools/codemap.py`. Functions other files can call, with their line; names built at run time are not in it.

## Files (load order)

### Core.lua (637 lines)

LibBound-1.0: the shared core of the Bound class addons (Lightbound, Chronobound, ...)

- Core.lua:57 `LibBound.IsSecret(v)`
- Core.lua:57 `ns.IsSecret(v)`
- Core.lua:65 `LibBound.Clean(v)`
- Core.lua:65 `ns.Clean(v)`
- Core.lua:72 `LibBound.Copy(t)`
- Core.lua:72 `ns.Copy(t)`
- Core.lua:79 `LibBound:NewAddon(addonName, ns, cfg)`
- Core.lua:84 `ns.Print(msg)`
- Core.lua:127 `ns.SetEmblem(tex, base)`
- Core.lua:146 `ns.InCombat()`
- Core.lua:155 `ns.ReadPlayerBuffs()`
- Core.lua:178 `ns.SpellName(spellID)`
- Core.lua:185 `ns.BestRank(list)`
- Core.lua:207 `LibBound.InstallMovers(ns)`
- Core.lua:232 `ns.ApplyPoint(frame, key)`
- Core.lua:266 `ns.BeginDrag(frame, key)`
- Core.lua:277 `ns.EndDrag(frame, key)`
- Core.lua:288 `ns.MakeMovable(frame, key, noDismiss)`
- Core.lua:409 `ns.ToggleMove()`
- Core.lua:428 `ns.ResetPositions()`
- Core.lua:447 `LibBound.InstallOverlays(ns)`
- Core.lua:448 `ns.CastOverlay(owner)`
- Core.lua:500 `LibBound.InstallLoader(ns, addonName, cfg)`
- Core.lua:503 `ns.Guard(m, what, ...)`
- Core.lua:514 `ns.Refresh()`
- Core.lua:563 `LibBound.InstallSlash(ns, addonName, cfg)`
- Core.lua:564 `ns.OnOff(v)`
- Events: ADDON_LOADED, PLAYER_ALIVE, PLAYER_DEAD, PLAYER_LOGIN, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_UNGHOST, SPELLS_CHANGED

### Skin.lua (286 lines)

LibBound skins: every colour, font, border and texture the frames use comes from the active skin, through ns.UI

- Skin.lua:17 `LibBound.DeriveSkin(base, over)`
- Skin.lua:112 `LibBound.InstallSkin(ns, opts)`

### Card.lua (659 lines)

LibBound cards: the one look for reminders (a buff that is missing or running out, water to conjure...)

- Card.lua:58 `LibBound.CardMouse(ns, f)`
- Card.lua:74 `LibBound.PlayerDead()`
- Card.lua:92 `LibBound.AfterCombat(fn)`
- Card.lua:106 `LibBound.MakeDismissable(ns, c)`
- Card.lua:269 `LibBound.DockRefresh()`
- Card.lua:321 `LibBound.MakeMinimizable(ns, c, key)`
- Card.lua:394 `LibBound.RightClickDismiss(ns, btn, box)`
- Card.lua:403 `LibBound.FitLabel(fs, width, text, short)`
- Card.lua:420 `LibBound.InstallCards(ns)`
- Card.lua:424 `ns.MakeCard(name, opts)`
- Events: PLAYER_REGEN_ENABLED

### Options.lua (886 lines)

LibBound options window: a sidebar with one page per feature, in the active skin

- Options.lua:21 `LibBound.InstallWidgets(ns)`
- Options.lua:38 `ns.UI.Button(parent, text, w, h)`
- Options.lua:62 `ns.UI.QuietButton(parent, text, w, h)`
- Options.lua:79 `ns.UI.Toggle(page, x, y, w, label, desc, get, set)`
- Options.lua:146 `ns.UI.DBToggle(page, x, y, w, key, label, desc, onSet)`
- Options.lua:153 `ns.UI.Slider(page, y, label, key, minV, maxV, step, suffix)`
- Options.lua:269 `ns.UI.Cycle(page, y, label, values, get, set, note, labelColor)`
- Options.lua:387 `ns.UI.Section(page, y, text)`
- Options.lua:398 `ns.UI.Note(page, y, text)`
- Options.lua:405 `ns.UI.NewPage(title, subtitle)`
- Options.lua:426 `ns.UI.KeyButton(page, y, label, dbKey, onSet, what)`
- Options.lua:478 `ns.UI.EditBox(page, y, label, get, set, opts)`
- Options.lua:525 `ns.UI.Syncer(fn)`
- Options.lua:532 `LibBound.InstallOptions(ns, cfg)`
- Options.lua:543 `ns.UI.TimerRow(p, label, key, note)`
- Options.lua:680 `ns.optionsState.Select(i)`
- Options.lua:839 `ns.OnLocked()`
- Options.lua:858 `ns.ToggleOptions()`
- Options pages: Extras (:571), Skin (:602), Procs (:735), DoTs (:742), Camp (:745), Stats (:749)

### Reminders.lua (93 lines)

LibBound reminders (since 98): when each buff reminder shows, and how early its warning comes

- Reminders.lua:29 `LibBound.InstallReminders(ns)`
- Reminders.lua:33 `ns.AddReminder(key, label, opts)`
- Reminders.lua:44 `ns.ShowWhen(key)`
- Reminders.lua:62 `ns.RemindersPage(UI)`
- Events: GROUP_ROSTER_UPDATE
- Options pages: Reminders (:71), Warning time (:84)

### Minimap.lua (164 lines)

LibBound minimap button: left-click options, shift- or middle-click unlocks the frames, an optional right-click action, drag to move around the...

- Minimap.lua:14 `LibBound.InstallMinimap(ns, cfg)`
- Minimap.lua:22 `ns.MinimapClick(_, button)`
- Events: PLAYER_LOGIN

### Travel.lua (263 lines)

LibBound travel panel: beside the game menu (Escape), the class's own ways to travel (a mage's teleports and portals, a shaman's Astral Recall...)...

- Travel.lua:26 `LibBound.InstallTravel(ns, cfg)`
- Events: BAG_UPDATE_DELAYED, PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED, SPELLS_CHANGED

### Carrot.lua (147 lines)

LibBound Carrot on a Stick: wear it while mounted, in the trinket slot picked on the Extras page, and put your own trinket back when you get off

- Carrot.lua:16 `LibBound.InstallCarrot(ns)`
- Carrot.lua:59 `ns.CarrotSlotID()`
- Carrot.lua:63 `ns.CarrotSlotItem(slotName)`
- Events: BAG_UPDATE_DELAYED, PLAYER_ALIVE, PLAYER_ENTERING_WORLD, PLAYER_EQUIPMENT_CHANGED, PLAYER_MOUNT_DISPLAY_CHANGED, PLAYER_REGEN_ENABLED, PLAYER_UNGHOST, UNIT_AURA

### Shots.lua (149 lines)

LibBound screenshots for the docs: "/<addon> shots" (not in the help) opens every options page, the unlocked frames and the travel panel in turn...

- Shots.lua:64 `LibBound.Shots(ns)`
- Events: PLAYER_REGEN_ENABLED

### Assign.lua (768 lines)

LibBound assignments: who in the group casts each raid-wide buff (the Prayers, Gift of the Wild, Arcane Brilliance, Amplify/Dampen Magic) and who...

- Assign.lua:131 `LibBound.AssignImpl.Newer(a, b)`
- Assign.lua:141 `LibBound.AssignImpl.Digest(records)`
- Assign.lua:156 `LibBound.AssignImpl.EncodeRecord(key, r)`
- Assign.lua:198 `LibBound.AssignImpl.Fill(c)`
- Assign.lua:211 `LibBound.AssignImpl.NewClient(env)`
- Assign.lua:213 `LibBound.AssignImpl.Wipe(c)`
- Assign.lua:220 `LibBound.AssignImpl.LockClock(c)`
- Assign.lua:235 `LibBound.AssignImpl.Capable(c, name, spell)`
- Assign.lua:245 `LibBound.AssignImpl.Owner(c, slot)`
- Assign.lua:251 `LibBound.AssignImpl.RecordedOwner(c, slot)`
- Assign.lua:255 `LibBound.AssignImpl.Targets(c, slot, caster)`
- Assign.lua:275 `LibBound.AssignImpl.Changed(c)`
- Assign.lua:284 `LibBound.AssignImpl.Apply(c, key, rec)`
- Assign.lua:307 `LibBound.AssignImpl.HelloMessage(c)`
- Assign.lua:311 `LibBound.AssignImpl.SchedulePump(c, delay)`
- Assign.lua:319 `LibBound.AssignImpl.Pump(c)`
- Assign.lua:349 `LibBound.AssignImpl.SendHello(c)`
- Assign.lua:355 `LibBound.AssignImpl.HelloSoon(c)`
- Assign.lua:361 `LibBound.AssignImpl.HelloSoonFire(c)`
- Assign.lua:362 `LibBound.AssignImpl.StartHelloLoop(c)`
- Assign.lua:367 `LibBound.AssignImpl.HelloTick(c, gen)`
- Assign.lua:377 `LibBound.AssignImpl.ScheduleRepair(c)`
- Assign.lua:383 `LibBound.AssignImpl.RepairFire(c)`
- Assign.lua:405 `LibBound.AssignImpl.ParseVersion(c, text)`
- Assign.lua:412 `LibBound.AssignImpl.Receive(c, text, channel, sender)`
- Assign.lua:438 `LibBound.AssignImpl.Expire(c)`
- Assign.lua:448 `LibBound.AssignImpl.RosterChanged(c)`
- Assign.lua:472 `LibBound.AssignImpl.SpellsChanged(c)`
- Assign.lua:494 `LibBound.AssignImpl.Edit(c, key, value)`
- Assign.lua:513 `LibBound.AssignImpl.SetOwner(c, slot, owner, choice)`
- Assign.lua:536 `LibBound.AssignImpl.OnEvent(c, event, ...)`
- Assign.lua:563 `LibBound.AssignImpl.Start(c)`
- Assign.lua:575 `LibBound.AssignImpl.Stop(c)`
- Assign.lua:605 `LibBound.AssignBackend()`
- Assign.lua:607 `LibBound.AssignOwner(key)`
- Assign.lua:616 `LibBound.AssignRecorded(key)`
- Assign.lua:624 `LibBound.AssignMe()`
- Assign.lua:629 `LibBound.AssignSet(key, name)`
- Assign.lua:638 `LibBound.AssignSlots(class)`
- Assign.lua:646 `LibBound.AssignWatch(fn)`
- Assign.lua:657 `LibBound.AssignLabel(key)`
- Assign.lua:673 `LibBound.AssignState(key)`
- Assign.lua:696 `LibBound.AssignToggle(ns, key)`
- Assign.lua:710 `LibBound.AssignPage(ns, UI, W)`
- Assign.lua:746 `LibBound.AssignCommand(ns, arg)`
- Assign.lua:760 `LibBound.StartAssign()`
- Events: ADDON_RESTRICTION_STATE_CHANGED, CHAT_MSG_ADDON, GROUP_JOINED, GROUP_LEFT, GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, SPELLS_CHANGED, UNIT_CONNECTION
- Options pages: Group (:714)

### BuffKey.lua (432 lines)

LibBound buff key: one key (set on the Extras page) that casts the next thing needed

- BuffKey.lua:56 `LibBound.InstallBuffKey(ns)`
- BuffKey.lua:321 `ns.BindBuffKey()`
- Events: GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED, UNIT_SPELLCAST_FAILED, UNIT_SPELLCAST_INTERRUPTED, UNIT_SPELLCAST_SENT

### ComboBar.lua (162 lines)

LibBound combo point bar: five pips (the addon's painted art), one lit with a glow for each combo point on your target, greyed out for the rest

- ComboBar.lua:26 `LibBound.BarLook(ns)`
- ComboBar.lua:33 `LibBound.ComboPoints()`
- ComboBar.lua:44 `LibBound.InstallComboBar(ns, opts)`
- Events: PLAYER_ENTERING_WORLD, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_TARGET_CHANGED, UNIT_POWER_FREQUENT, UPDATE_SHAPESHIFT_FORM
- Options pages: Combo points (:155)

### PowerBar.lua (340 lines)

LibBound resource bar

- PowerBar.lua:59 `LibBound.InstallPowerBar(ns, opts)`
- Events: PLAYER_ENTERING_WORLD, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, UNIT_DISPLAYPOWER, UNIT_MAXPOWER, UNIT_POWER_FREQUENT, UPDATE_SHAPESHIFT_FORM
- Options pages: (title built in code) (:307)

### CooldownSkin.lua (248 lines)

LibBound Cooldown Manager skin

- CooldownSkin.lua:25 `LibBound.InstallCooldownSkin(ns, opts)`
- Events: ADDON_LOADED, PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED
- Options pages: Cooldown Manager (:210)

### Service.lua (333 lines)

LibBound Service: sell what the class can do (mage portals, rogue lockboxes) in Trade. * Announce: one key press, click or `/<slash> announce`...

- Service.lua:34 `LibBound.ServiceWords(text)`
- Service.lua:65 `LibBound.ServiceMatch(text, spec, fromWhisper)`
- Service.lua:97 `LibBound.ServiceFill(template, fills)`
- Service.lua:109 `LibBound.ServiceLink(link)`
- Service.lua:132 `LibBound.InstallService(ns, service)`
- Service.lua:159 `ns.ServiceMessage()`
- Service.lua:160 `ns.ServicePreview()`
- Service.lua:179 `ns.ServiceAnnounce()`
- Service.lua:210 `ns.ServiceOnChat(event, text, sender, _, channelName, _, _, _, _, baseName)`
- Service.lua:245 `ns.BindServiceKey()`
- Service.lua:274 `ns.ServicePage(UI)`
- Events: PLAYER_REGEN_ENABLED, (built in code, line 260)
- Options pages: (title built in code) (:275)

### Cleanse.lua (1374 lines)

LibBound Cleanse: group members (and pets) carrying a debuff you can remove, one click each, plus a mouseover key per spell

- Cleanse.lua:68 `LibBound.InstallCleanse(ns, cfg)`
- Cleanse.lua:604 `ns.CleanseIgnoreChanged()`
- Cleanse.lua:1128 `ns.ApplyCleanseKey()`
- Cleanse.lua:1321 `ns.CleansePage(UI)`
- Events: GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, SPELLS_CHANGED, UNIT_AURA, UNIT_PET
- Options pages: (title built in code) (:1322)

### WeaponStone.lua (190 lines)

LibBound weapon stone / oil card (off by default), taken from Ragebound's Stone.lua (same settings, so a warrior's settings carry over): your main...

- WeaponStone.lua:50 `LibBound.InstallWeaponStone(ns, cfg)`
- WeaponStone.lua:71 `ns.StoneKind()`
- WeaponStone.lua:94 `ns.BestStone(kind)`
- WeaponStone.lua:173 `ns.WeaponStoneOptions(p, UI)`
- Events: BAG_UPDATE_DELAYED, PLAYER_ENTERING_WORLD, PLAYER_EQUIPMENT_CHANGED, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, UNIT_INVENTORY_CHANGED

### Camp.lua (141 lines)

LibBound Camp Benefits

- Camp.lua:40 `LibBound.InstallCamp(ns)`
- Camp.lua:65 `ns.CampFeatures()`
- Camp.lua:93 `ns.CampMissing()`
- Camp.lua:127 `ns.CampOptions(p, UI)`
- Events: PLAYER_REGEN_ENABLED, UNIT_AURA

### ProcWatch.lua (390 lines)

LibBound ProcWatch: a buff (a proc) shown while you have it, in combat too, although Forever hides buffs from addons in combat

- ProcWatch.lua:41 `LibBound.InstallProcWatch(ns, list)`
- ProcWatch.lua:323 `ns.ProcReport()`
- ProcWatch.lua:373 `ns.ProcWatchOptions(p, UI)`
- Events: PLAYER_ENTERING_WORLD, PLAYER_REGEN_ENABLED, PLAYER_TALENT_UPDATE, SPELLS_CHANGED

### ReactiveWatch.lua (286 lines)

LibBound ReactiveWatch: abilities that light up when something happens (Revenge after you block, dodge or parry; Overpower after the target...

- ReactiveWatch.lua:36 `LibBound.InstallReactiveWatch(ns, list)`
- ReactiveWatch.lua:268 `ns.ReactiveOptions(p, UI)`
- Events: ACTIONBAR_UPDATE_USABLE, PLAYER_ENTERING_WORLD, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_TARGET_CHANGED, SPELLS_CHANGED, SPELL_UPDATE_COOLDOWN, SPELL_UPDATE_USABLE, UNIT_HEALTH, UNIT_POWER_FREQUENT, UNIT_SPELLCAST_SUCCEEDED, UPDATE_SHAPESHIFT_FORM

### DotWatch.lua (1209 lines)

LibBound DotWatch (since 81): your own debuffs on your current hostile target, with the time left drawn by the game

- DotWatch.lua:75 `LibBound.InstallDotWatch(ns, list, opts)`
- DotWatch.lua:173 `ns.DotSlots()`
- DotWatch.lua:415 `ns.DotRefresh()`
- DotWatch.lua:521 `ns.DotNote(text)`
- DotWatch.lua:578 `ns.DotSent(castGUID, name)`
- DotWatch.lua:584 `ns.DotCast(id, castGUID)`
- DotWatch.lua:758 `ns.DotReport()`
- DotWatch.lua:789 `ns.DotWatchOptions(p, UI)`
- Events: NAME_PLATE_UNIT_ADDED, NAME_PLATE_UNIT_REMOVED, PLAYER_ENTERING_WORLD, PLAYER_FOCUS_CHANGED, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_TARGET_CHANGED, SPELLS_CHANGED, UNIT_AURA, UNIT_SPELLCAST_SENT, UNIT_SPELLCAST_SUCCEEDED

### Stats.lua (497 lines)

LibBound Stats: a small panel beside the character sheet with the stats your class and spec gear for, so it is never empty the first time it opens

- Stats.lua:187 `LibBound.StatTreePoints()`
- Stats.lua:215 `LibBound.InstallStats(ns)`
- Stats.lua:223 `ns.StatPresets(list)`
- Stats.lua:256 `ns.StatsPreset()`
- Stats.lua:285 `ns.StatsLines()`
- Stats.lua:409 `ns.StatsAttach()`
- Stats.lua:432 `ns.StatsOptions(p, UI)`
- Events: ADDON_LOADED

### BuffTimer.lua (465 lines)

LibBound buff timers: a card that warns before a long buff runs out, with a countdown, and (when "keep following" is on) a "has run out" card with...

- BuffTimer.lua:50 `LibBound.FormatTime(s)`
- BuffTimer.lua:59 `LibBound.MakeLookFrame(name, art, look)`
- BuffTimer.lua:123 `LibBound.InstallBuffTimers(ns)`
- BuffTimer.lua:129 `ns.BuffsAway()`
- BuffTimer.lua:143 `ns.MakeBuffTimer(cfg)`
- BuffTimer.lua:430 `ns.UpdateBuffTimers()`
- BuffTimer.lua:433 `ns.BuffLookOption(p, UI, key)`
- BuffTimer.lua:448 `ns.TestBuffTimer(key)`
- Events: PLAYER_ALIVE, PLAYER_ENTERING_WORLD, PLAYER_MOUNT_DISPLAY_CHANGED, PLAYER_REGEN_DISABLED, PLAYER_REGEN_ENABLED, PLAYER_UNGHOST, PLAYER_UPDATE_RESTING, SPELLS_CHANGED, UNIT_AURA, UNIT_POWER_FREQUENT, UNIT_SPELLCAST_SUCCEEDED

## Slash commands

- `announce`: Service.lua:202
- `assign`: BuffKey.lua:62
- `cleanse`: Cleanse.lua:1169
- `dots`: Core.lua:583
- `explain`: Core.lua:594
- `grid`: Core.lua:571
- `ignore`: Cleanse.lua:1142
- `lock`: Core.lua:568
- `minimap`: Core.lua:592
- `move`: Core.lua:569
- `procs`: Core.lua:581
- `reset`: Core.lua:570
- `shots`: Core.lua:597
- `stats`: Core.lua:585
- `unlock`: Core.lua:567

## Saved settings (in each addon's own SavedVariables)

Defaults: camp, campIcon, campKeep, campMinutes, campSound, carrotPrev, carrotSlot, carrotSwap, cdmSkin, cpPoint, dotMinimizable, dotOthers, dotOthersPoint, dotPoint, dotPulse, dots, explain, gbPoint, gridSize, minimap, minimapAngle, quietMounted, quietResting, snap, travel, wellFed, wellFedIcon, wellFedKeep, wellFedMinutes, wellFedSound, wellRested, wellRestedIcon, wellRestedKeep, wellRestedMinutes, wellRestedSound, wfPoint, wrPoint.

More are made in a loop: Cleanse.lua:72, Core.lua:110, Core.lua:111, DotWatch.lua:110, ProcWatch.lua:367, ProcWatch.lua:368, ProcWatch.lua:369, ProcWatch.lua:370, ReactiveWatch.lua:260, ReactiveWatch.lua:261, ReactiveWatch.lua:262, ReactiveWatch.lua:263, Reminders.lua:35, WeaponStone.lua:53.

Read or written without a default of its own: buffKey, campMissing, campWant, cdmTurnOn, clBox, clCell, clEnabled, clIgnore, clIgnoreIDs, clMode, clNames, clPerRow, clPets, clPoint, clProbe, clQuiet, clRange, clRows, clSolo, clSound, comboAlways, comboBar, comboPulse, dotDur, groupCard, item, minimapIcon, minimized, optionsPage, powerAlways, powerBar, powerLook, powerNumber, powerVertical, prayerMin, scales, serviceAutoWhisper, serviceChannel, serviceInterval, serviceKey, serviceMessage, serviceOn, serviceReply, serviceSkill, serviceSound, serviceTriggers, shots, skin, slot, stKind, stats, statsPoint, statsRows, statsSpec, stone.
