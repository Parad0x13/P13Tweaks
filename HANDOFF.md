# P13Tweaks – Handoff (2026-12-29, v0.39.0)

## v0.39.0 (2026-12-29) - Mobs-only plan uses fast respawns ("hyperspawns"). Simulated offline only, NOT tested in game.
- User asked to plan around hyperspawns, then said yes to automatic detection.
- Source 1: respawns already witnessed by `Farm/Witness.lua` (`ns.RespawnEstimate`), from 3 per kind on. The WTF file had 154 over 50 kinds; most kinds with 3+ sit around 65-90 s. Biased short: you have to be standing there to see one.
- Source 2, `NoteSpot` (LevelPlanGrind.lua): kills within 100 yd of a visit's first kill against QuestieDB's points (140 yd). Respawn <= N x T / (K - N), only once K >= 2N + 5 (one layer change can refill a place once; GUIDs are scrambled so layers can't be told apart). <= 120 s is saved in `P13TweaksDB.hotspots`, for all characters.
- `BestSpotIn`: a spot takes at least (kills - points) / supply, supply = sum of 1/respawn. Kinds not measured get the middle measured time (10+ kinds), else 300 s. Steps where at least half the spawns are measured fast get "(fast respawns)" in the title.
- Option `levelPlanRespawn` (default on). `/p13 killspeed` lists the places. Quest planner unchanged.
- Replans on /reload, level-up, the 10th measured kill, or "Recalculate from here"; a newly found place waits for the next of those.
- Known gaps, told to the user: mobs-only looks at one continent; no elites, dungeons or groups; straight-line walking; can't see crowded spots.
- **Next**: user grinds one spot solo for 10-15 min (style: mobs only), `/p13 killspeed`, `/reload`. Then read `killTimes`, `hotspots` and `killspeedDebug` from the WTF file. When this was written it had no `killTimes` yet (last saved by v0.36.0).

## v0.38.0 (2026-12-29) - Finds the fastest mobs to level on, by itself. Simulated offline only, NOT tested in game.
- User: test XP against mob level with nothing to enable; is it only the level difference or also mob type; why not just passive mobs, or the best kill-to-downtime.
- `LevelPlanGrind.lua`, on top of the v0.37.0 recorder: per kind of mob (`killTimes[char].mobs`), real XP without rested bonus against the formula (`xr`/`xn`, raw in `.xp["yours:its"]`), and real time between fights (`.gaps`: walking/standing by GetUnitSpeed every 0.25 s; dropped when mounted, resting area, grouped, dead, at an NPC, or over 2 min).
- `ns.KillXP(L, M, name)` and `ns.KillSeconds(L, M, name)` use a kind's own figures from 5 kills on; the mobs-only planner passes names, the quest planner doesn't. Measured rest time replaces the 25 s estimate. The planner's walk between mobs still comes from spawn density.
- `ns.TellFastest`: one chat line after 10 kills and at each level-up. `/p13 killspeed`: by level, top 5 kinds, passive against aggressive, XP check; also saved in `P13TweaksDB.killspeedDebug`. Option `levelPlanMeasure` (default on).
- To check in game: GetUnitSpeed / UnitReaction / UnitCreatureType not secret; the rested text really is "(+N ..." and part of the total. A kind with odd XP also shifts its level's average.

## v0.37.0 (2026-12-29) - Leveling plan: mob level from measured kill times, or a slider. NOT tested in game.
- User: recommended mobs are no threat, wants a level slider, or better: record how long kills take and calculate from that. (An earlier recorder of whole play was removed 2026-12-04; this one only times fights, at the user's own ask.)
- `LevelPlanGrind.lua`: recorder (PLAYER_REGEN_*, target level, KillsToLevel's XP message -> `ns.NoteKill`; no CLEU). `P13TweaksDB.killTimes[char].d[levelDiff] = { n, fight, loss, ln }`, `.deaths[levelDiff]`; solo, outdoors, normal mobs. Used from 10 kills on.
- `ns.KillSeconds(L, M)` = fight + 3 s loot + loss x 25 s rest (estimates: LOOT_S, REST_S; FIGHT_UP 1.12 / LOSS_UP 1.25 per level for levels not measured). Replaces the flat 20 s in the mob and quest planners. The quest bar against grinding (`GrindS`) never gets faster than the old 20 s: quests stay first.
- `BestSpot` now tries every "only mobs from level X up" and keeps the best XP for the time. Automatic reach: +1, then +2/+3 when fights go well (`AutoReach`), less after deaths.
- Slider `levelPlanMobPick` / `levelPlanMobAim` (-2..+4), also in the plan's title menu ("Level of mobs to kill"). `/p13 killspeed` prints the measurements.
- To check in game: whether own health/mana and UnitLevel("target") are readable (not secret) at PLAYER_REGEN_DISABLED; if not, `loss` stays nil. Read `killTimes` from the WTF file.

## v0.36.0 (2026-12-29) - Leveling plan: click a mob to target it + "P13 Target" macro. NOT tested in game.
- User: click the enemies in the plan to target the nearest, better: a generated macro to spam from the hotbar.
- `LevelPlan.lua`: secure buttons (`targets`, parent UIParent, placed by screen position so the plan window doesn't become protected) lie over each mob line; left-click = `/targetexact <name>` (quest lines also set the waypoint as before), right-click = leave the mob out of the macro (`Me().targetSkip`). Hidden on PLAYER_REGEN_DISABLED, placed again by the Update after combat.
- Macro "P13 Target": made only when asked (title menu "Get the target macro...", `/p13 target`), put on the cursor with PickupMacro. `UpdateMacro` rewrites it (EditMacro, out of combat, macro window closed) with the current step's unfinished mobs: `/targetexact [noharm][dead]Name` lines, max 255 characters (~5 names). Order = plan order, not distance across kinds (macros can't compare distances).
- Several kinds of mob are now real separate rows. Quest tasks carry `mobNames` (named mob first, then the other droppers). Option `levelPlanTarget` (default on).
- Checked in Blizzard's source: TARGET_EXACT -> `TargetUnit(name, true)`; SecureActionButton `useOnKeyDown`.
- Open question to user: "Shen'dorei Windwell" (NPC 271929, no factionID, 1500+ spawns in 16 zones) is listed as a mob by the mobs-only planner; probably a world object. Offered to skip NPCs without a faction, no answer yet.

## v0.35.55 (2026-12-29) - Leveling plan: each mob on its own line. NOT tested in game.
- User (Desktop\link.png, 0.35.54 working in game for a mobs-only step): the listed enemies can be their own line items. With 2-3 kinds of mob, `TaskText` now writes "Kill about N of these around here:" and one indented line per mob; one mob stays on one line. The task's `namesLv` became `mobs` = { { name, lvText } }.

## v0.35.54 (2026-12-29) - Leveling plan: level of the mobs to kill.
- User: kill lines should mention the level / level range of the mobs. Now "Kill 10 Young Wolf (level 1-2)", "Get 8 X from Y (level 5-6)", and each name in a mobs-only line has its own.
- `ns.MobLevelText(lo, hi)` (LevelPlanGrind.lua) from QuestieDB min/maxLevel. Tasks carry `lvText` (quests) / `mobs` + `kills` (mobs only); `text` stays without levels and `TaskText` (LevelPlan.lua) adds them, so the toggle `levelPlanMobLevels` (default on) needs no replan.
- For item drops the level is that of the one mob named in the line, not of every mob that drops it.

## v0.35.53 (2026-12-20) - Quest-tracker taint error: automatic taint scan. Diagnostic only, NOT tested in game.
- User pasted (15:18, v0.35.52): "GetAuraDataByIndex(): Auras cannot be accessed when secret while tainted by 'P13Tweaks'", stack EditModeManager OnEvent EDIT_MODE_LAYOUTS_UPDATED -> UpdateLayoutInfo -> InvokeOnAnyEditModeSystemAnchorChanged -> secureexecuterange.
- Traced in Blizzard source (scratchpad blz/, via tools/casc_named.py): the only system frame on that path that reads auras is EditModeObjectiveTrackerSystemMixin:OnAnyEditModeSystemAnchorChanged -> ObjectiveTrackerFrame:Update(MOVED) -> container/module Update -> ScenarioObjectiveTracker:LayoutContents -> ShouldShowMawBuffs (Blizzard_MawBuffs) -> C_UnitAuras.GetAuraDataByIndex("player",1,"MAW"). Same symptom Questie caused at v0.19.5.
- Grep: P13 never touches the tracker. Things that can reach it: QuestShare SelectInGame (C_QuestLog.AddQuestWatch + C_SuperTrack.SetSuperTrackedQuestID, on click only), user waypoints + SetSuperTrackedUserWaypoint (Character, LevelPlan, MapDungeonQuests), WorldMapFrame:SetMapID, FollowClick SetAttribute on TargetFrame/PartyFrame (Edit Mode system frames). Not proven.
- Core.lua `ns.TaintScanTracker(trigger)`: issecurevariable over the tracker frame, its modules + their blocks, MawBuffsBlock, EditModeManagerFrame + every registered system frame, the mixins and globals on that path, and every _G key P13 wrote. Runs 2 s after each EDIT_MODE_LAYOUTS_UPDATED and 30 s after PLAYER_ENTERING_WORLD; `/p13 taintscan` runs both scans. Last 5 in `P13TweaksDB.taintScanTracker`.
- **Next**: after the error shows again, /reload, then read `taintScanTracker` from the WTF file (the scan right after the error). A "<- P13Tweaks" entry on the tracker / Edit Mode path is the cause.

## v0.35.52 (2026-12-16) - Zephras Isle probable forges. NOT tested in game.
- User: "I hear there is one in Shen'dar village". QuestieDB has no subzone names; zone 16593 has two <Blacksmith> NPCs: Aedi Thriceforged 44.88,44.37 (next to Messana Crestwind <Miner>, innkeeper Coriella 43.0,43.2, mage trainer - presumed Shen'dar, unconfirmed) and Daeann Steelwind 65.47,80.28 (next to Halavuul Cragwind <Mining Trainer>).
- `ProfCap.lua` `ZEPHRAS_FORGES`: both added to the "FORGE" list (sub "by <NPC>, not confirmed"; FORGE_SAFE now keeps `sub`). Learned forges still win when closer. If one of these has no forge, remove it.

## v0.35.51 (2026-12-16) - Forges learned in game (Zephras Isle). NOT tested in game.
- User: Zephras Isle has forges but Mark closest Forge didn't find them. QuestieDB has NO forge objects in zone 16593 (only a Basic Campfire). The client's Zephras map files (world 2991, scratchpad zforge.py: obj0 MDDF + WMO MODI, M2 names) have no forge/anvil doodads either; only 4 WMOs (7704159) holding "TwilightsHammer_SmeltingPot_02", unknown if usable. Forges are server-placed gameobjects.
- `ProfCap.lua`: `P13TweaksDB.forges` = learned forges { uiMap, x, y, name, how }. Learned from UNIT_SPELLCAST_SUCCEEDED of a "Smelt ..." spell (how "smelt", exact) and from GameTooltip showing a world object whose first line is a forge name or ends in "Forge" (not The Black Forge; owner UIParent, no mouseover unit, no item; how "hover" = player's spot, upgraded by a later smelt within 40 yd). Chat line "Forge remembered: ...". Tooltip check is pcall'd (secret values) and runs from the Object TooltipDataProcessor post-call + GameTooltip OnShow.
- `GuideToForge`: nearest of learned forge vs QuestieDB FORGE_SAFE (learned counts as safe), else any QuestieDB forge with the warning. `GuideTo` split: `ShowChoice(c, note)` does the waypoint + chat line.
- If hover learning doesn't fire on Zephras, the forge's tooltip probably isn't on GameTooltip/UIParent or has another name: smelting once there still works.

## v0.35.50 (2026-12-16) - Mark closest Forge (smelting), for miners. NOT tested in game.
- User: "If the user has the Mining Profession add an option to mark the closest place they can smelt at".
- `ProfCap.lua`: QuestieDB objects named Forge / Heated Forge / The Great Forge / Thunder Bluff Forge -> key "FORGE" (names checked in QuestieDB Forever object data; The Black Forge and Dredan's Forge left out). `BuildSafeForges` (lazy, first use) keeps forges within 80 yd of an own-faction VENDOR/REPAIR/INN/blacksmith-trainer spawn as "FORGE_SAFE"; `GuideToForge` uses that on this continent, else any forge + a yellow "may be in enemy territory" line.
- Where: portrait right-click menu "Mark closest Forge (smelting)" (only when Mining is learned; under the existing classTrainerMenu option, tooltip updated), Character tab > Professions: "Forge" button on the Mining row, `/p13 forge`.
- No Lua syntax check run (lupa install was blocked); diff read by hand.

## v0.35.49 (2026-12-13) - Gear "about the same" band widened to +-5%. NOT tested in game.
- User (Desktop\fff.png): Pawn said Dusty Belt (41 armor, +2 Agi +2 Spi) is +50% (BM scale) over Fine Leather Belt (40 armor, +2 Agi +2 Sta); P13 said "worse -4%". Not a bug: the swap is 2 Sta vs 2 Spi; Pawn's Classic hunter scale (Pawn/ClassicHawsJon.lua) has Spi 0.7 / Sta 0.1 / Agi 1, P13's built-in levelling BM has Sta 0.75 / Spi 0.6 / Agi 2.6. RXPGuides is disabled for Myrrah-Emarin, so built-in weights are used.
- `CharProgress.lua`: `SAME_PCT = 5` (was 3) for the tooltip verdict; `ns.GearUpgradeFactor` (1.05) now used by BagUpgrades, Character.lua vendor search and PartyGear instead of the hard-coded 1.03.

## v0.35.48 (2026-12-13) - Teammate gear hints skip items that are an upgrade for you. NOT tested in game.
- User: a belt in their bags got the teammate (green person) icon while Pawn said it was an upgrade for them.
- `CharProgress.lua`: new `ns.IsMyUpgrade(link, lines)` = own "P13: upgrade" verdict for the main tree (TreeVerdict kind "up"); red can't-use lines -> false, except "Requires Level".
- `PartyGear.lua` `MineToo`: no bag icon, no chat line; tooltip line greyed with "- but it's an upgrade for you too". Icons redraw 0.5 s after PLAYER_EQUIPMENT_CHANGED.
- Only P13's own scoring is checked, not Pawn's. If P13 and Pawn disagree on the belt, the icon stays: then compare the "P13: upgrade/worse" tooltip line with Pawn.

## v0.35.47 (2026-12-13) - Leveling plan: target mobs up to 3 levels above you are no longer "too hard". NOT tested in game.
- Snapshot (Myrrah-Emarin, Alliance Skyborne hunter 19, 18117/21300 XP, Menethil Harbor): plan sent her to Redridge (Defias Brotherhood hand-in, Hilary's Necklace) then Stormwind (Friend of the Library), ~22 min estimated.
- Cause: `TooHard` ruled out Young Crocolisk Skins (484, 1750 XP Forever, 4 skins from Young Wetlands Crocolisk 21-22, hand-in at Menethil dock) because `ar.M` (avg 21.5) > L+2, though `DANGER` already allows 22 and she was killing them (hjmm.png). Every other Wetlands quest needs level 20; Daily Delivery (469, 830 XP) starts mid-Wetlands.
- `LevelPlanQuests.lua`: new `TOO_HARD = 3` used by `TooHard` and `WhyNot` (non-elite targets). Elite/boss rules unchanged.
- Still open (seen in this snapshot): travel is a straight line at 7 yd/s (Menethil -> Lakeshire runs through mountains / level-50 zones), no flight paths, and home plans never get a hearthstone step.
- Data checked offline with QuestieDB JSON (scratchpad qdb/) + `QuestieDB/support/Forever/QuestXP/xpDB-classic.lua`.

## v0.35.46 (2026-12-13) - Pet bar block: automatic taint scan. Diagnostic only, NOT tested in game.
- User screenshot (Desktop\hjmm.png, Myrrah with Tallstrider pet): pet bar SetShown blocked again on 0.35.45. blockedLog stack is identical to v0.31.91 (BONUSACTIONBUTTON1 keybind -> CastPetAction -> PET_BAR_UPDATE -> PetActionBar OnEvent line 77 UpdateShownButtons). No taint.log on disk (taintLog was never turned on).
- Grep found no P13 code touching the pet bar path (no hooks on CooldownFrame_Set, Spell mixin, pet globals; tooltip post-calls are Item/Unit only).
- Core.lua `ns.TaintScan(trigger)`: `issecurevariable` over every field of PetActionBar, PetActionButton1-10 (+ container/cooldown/icon/AutoCastOverlay/Flash/HotKey), the action bar / spell mixins, a list of globals the update reads, and every `_G` key written by P13Tweaks. Saved to `P13TweaksDB.taintScan.found` ("label <- addon"). Runs automatically on the first PetAction block of a burst; also `/p13 taintscan`.
- **Next**: after the next pet-bar block + /reload, read `taintScan` from the WTF file; the P13Tweaks-tainted entry there is the cause.

## v0.35.45 (2026-12-13) - Ironforge drawn from its own minimap pictures. NOT tested in game.
User confirmed 0.35.44's painted map, then asked for the drawn version (like Undercity).
- Found with a scratch scan of every WMO placed (obj0 MODF) in tiles 32-35 x 39-42: Ironforge = Forever's copy FDID **7801267** (WMO id 20884, 104 groups, 108 minimap pictures), placed by tile **col 33 row 40**, origin world (-5009, -849) = the gate, **yaw 309.5** (Undercity is 179.5). Generated extents X -5076..-4588, Y -1386..-849 = the real city, so the turn direction is right.
- `tools/gen_terrain_data.py`: CITIES has 1455; each city now writes `rot` (radians, 180 - yaw) into `ns.TerrainCities[map].rot`; `CITY_DEBUG=1` prints each city's world extents.
- `MapTerrain.lua` `DrawCity`: general turned drawing. Each picture gets the map-aligned box around it, `SetTexCoord` with 8 values turns the picture inside, texture set with `CLAMPTOBLACKADDITIVE` wrap so outside the picture is transparent (WeakAuras does the same). At rot 0 the coordinates are exactly the old `(1,0, 0,0, 1,1, 0,1)`.
- Unconfirmed: that the pictures line up with the player arrow and that the clamp leaves no dark edges between overlapping boxes.

## v0.35.44 (2026-12-13) - Ironforge keeps the game's city map
User: in Ironforge the map showed "the larger map", not the city. Same cause as Undercity in v0.31.18: terrain tiles are a top-down view, so on Ironforge's map (uiMap 1455) they showed the mountain surface over the city. `MapTerrain.lua` `UNDERGROUND_CITY` now has 1455 -> painted map. Not tested in game. Possible later: draw it from the city WMO's minimap pictures like Undercity (`tools/gen_terrain_data.py` CITIES, needs Ironforge's WMO FDID and placing map tile).

## v0.35.43 (2026-12-11) - Teammate upgrades (tooltip, bag icon, chat)
- User: hovering an inventory item should say if it's better for a teammate; also a chat alert and a special icon.
- New `Features/PartyGear.lua` (prefix `P13Gear`): each member sends W^ (their main-tree weights from CharProgress `TipWeights`, ITEM_MOD_ -> "~", _SHORT -> "!") then G^ (class, level, dual wield, 2H, own score per slot 1-18), R^ = ask resend, X = off. Receiver scores items with `ns.GearScoreWith(link, w, class)` vs the weakest fitting slot (same rule as BagUpgrades: > worst*1.03+0.5).
- Wearability: classic class armor/weapon tables (mail/plate at 40 -> "once they're level 40"), "Classes:" tooltip line, greys excluded. Forever proficiency rules NOT verified.
- Soulbound without "You may trade" line: no icon/chat, tooltip greyed "but it's soulbound".
- Bag icon: green UI-Toast-FriendOnlineIcon bottom-left, drawn via new `ns.bagButtonHooks` / `ns.RefreshBagMarks` in BagQuestIcon.lua (game bags + Bagnon). Chat: once per item+teammate per session, max 5 lines.
- CharProgress.lua: `Score` takes optional classToken; exports `ns.GearWeights`, `ns.GearScoreWith`, `ns.GearSlotNames`.
- Options: /p13 > Misc > "Teammates' gear" (partyGear, partyGearTooltip, partyGearIcon, partyGearChat). Commands `/p13 gear`, `/p13 geardemo` (pretend teammate, own class, gear 60%, empty hands/feet/back).
- NOT tested in game; no Lua syntax checker available (not even load-tested).

## OPEN (2026-12-10, v0.35.41, no code change) - pet bar SetShown blocked again (see v0.35.46: taint scan added)
- User screenshot (Desktop\wrong.png): "the game blocked PetActionButton10:SetShown() / PetActionBarButtonContainer10:SetShown() (ADDON_ACTION_BLOCKED)" - same as v0.31.91, so removing SlotReady's shared Cooldown-metatable hooks did NOT fix it (or wasn't the only cause).
- SavedVariables on disk (written 15:29) predate the event: no stack yet. Core.lua handler does save it (blockedLog max 10, blockedAny max 20; 20 entries per burst).
- Blizzard code read (casc_named.py -> scratch): PetActionBarMixin:Update -> UpdateButtonState (GetPetActionInfo, `_G[name]`/`_G[texture]` for token actions, Spell:ContinueWithCancelOnSpellLoad) -> UpdateCooldowns (CooldownFrame_Set; if GameTooltip:GetOwner()==button then button:OnEnter -> tooltip, so our TooltipDataProcessor/HookScript tooltip hooks in CharProgress.lua:888 and QuestShare.lua:2178 run inside) -> ActionBarMixin:UpdateShownButtons (ActionBar.lua ~201: numButtonsShowable, GetAttribute("statehidden"), GetShowGrid, HasAction) -> SetShown blocked. Suspects: tooltip post-calls writing to tooltip/button fields, or a leaked/overwritten global read there. Unconfirmed.
- **Next**: user asked to `/console taintLog 1`, reproduce (pet ability in combat), `/reload`; then read `_forever_\Logs\taint.log` (names the tainting variable + our file/line) and blockedLog. Tell user to `/console taintLog 0` after the fix.

## v0.35.36 (2026-12-08) - Cave view arrow in dungeons
- User (Desktop\ann.png): 0.35.33 fixed the Cave view size/position in SFK, but P13's yellow arrow didn't point where they faced. Presumed cause: GetPlayerFacing is nil/secret inside instances, so the arrow sat at rotation 0. Now a 16 px dot (Media\Dot.tga) instead when facing is hidden (arrow kept when the minimap rotates). User said not to worry beyond an easy fix. NOT tested in game.

## v0.35.35 (2026-12-08) - FPS drop opening the map (suspected)
- User: "fps issues when bringing up the map". Suspect: 0.35.23's `OtherFaction` (startedBy + Npc friendlyToFaction lookups per quest) runs inside `Entries`, which Redraw re-runs every 3 s and on map open (poll OnShow wipes cacheOf), and the picker runs for every dungeon. Now cached per quest id (`otherFactionCache`). Unconfirmed that this was the cause; if it persists, measure (debugprofilestop into SavedVariables) rather than guess. Other today's per-tick work (CaveCheck 0.25 s, MapMemory Restore on open) is cheap C_Map calls.

## v0.35.34 (2026-12-08) - blocked-action log no longer flooded by map pin noise
- User got "the game blocked PerformEmote() (ADDON_ACTION_BLOCKED)" x2 in SFK (P13 has no emote code: we're being blamed via taint). By the next /reload `blockedLog` held only 10 harmless `SetPassThroughButtons` entries (Blizzard_MapCanvas, combat) and the PerformEmote ones were gone. Core.lua now skips those known pin-noise entries in both `blockedLog` and `blockedAny`. **Open**: PerformEmote cause unknown until it happens again and is read from `blockedLog` (stack).

## v0.35.33 (2026-12-08) - Cave view drawn small and off-centre when it turns on by itself
- User screenshot (Desktop\bad.png, SFK, Myrrah-Novus): auto Cave view on, black pane, minimap picture a small circle at the bottom-left while P13's arrow and party dots sat in the middle. Cause (best guess): started while the map pane was still sizing up; the minimap picture kept that early size/place. Now Cave view only starts once the map has been open > 0.6 s (`cave.openedAt`, set in the poll frame's OnShow), and `CaveLayout` nudges the minimap size (base-1, then base) 0.1 s later so it redraws. SFK note: the game's best map is a real SFK map inside the keep (fff.png: "The Courtyard" floor) but nil in some open-air parts (bad.png), where 0.35.31 shows Silverpine + Cave view. NOT tested in game.

## v0.35.32 (2026-12-08) - Cave view in dungeons with no map
- User: "Can't it be the minimap stuff too like it is for the regular overworld?" MapTerrain.lua `NoMapDungeon()` (in an instance and GetBestMapForUnit nil, e.g. SFK): `CavePossible` is true there whatever map is shown, and `CaveCheck` turns Cave view on by itself once per visit (`cave.autoOn`); the button still toggles back to the entrance-zone map (0.35.31). Option `mapCaveView` tooltip says so. NOT tested in game.

## v0.35.31 (2026-12-08) - SFK black map: real cause and fix
- 0.35.30's log: inside SFK (instance id 33) `C_Map.GetBestMapForUnit("player")` is **nil**. The map opened on Azeroth (947), then MapMemory's "same zone as when closed" test matched nil == nil (`s.playerMap` was nil) and switched to the saved map (Kalimdor 1414) at the saved zoom: open sea, drawn black (mapTerrainBlackSea). Map 310 was not involved this time.
- Fix: `FixBlankMap` first: in an instance with no best map, `ns.DungeonEntranceMap(instID)` (MapDungeonQuests.lua: `KEY_OF_INSTANCE` classic instance ids -> `ENTRANCE_AREA` -> ZoneDB uiMap) else `mapLastPlayerMap`; SetMapID to it at the game's zoom, saved view untouched. `Save` skips while in such a dungeon. The playerMap comparison now needs a non-nil playerMap. Diagnostic removed (`mapDungeonDebug` is cleared on map open). Forever's own dungeons have no entrance entry: they fall back to `mapLastPlayerMap`. NOT tested in game.

## v0.35.30 (2026-12-08) - SFK map still all black: diagnostics
- After 0.35.29 + /reload the SFK map was still all black and nothing was logged (no `mapFallbackLog`, no `mapLastPlayerMap`): the shown map passes `Drawable` (has MapInfo + art layers) yet draws black. TEMPORARY `DebugDungeonMap` in MapMemory.lua `Restore` writes `P13TweaksDB.mapDungeonDebug` (last 5 map opens inside an instance: cur/best map, instance name/id, per map: name, type, parent, artID, group floors, art layers with sizes and texture counts / first file id). Remove once SFK is understood.

## v0.35.29 (2026-12-08) - blank world map inside Shadowfang Keep
- User: "Shadowfang keep map is messed up" / "It doesn't show when I'm in the dungeon". Inside SFK the game's best map is 310 (Mainline SFK), which has no art on Forever: Blizzard's SetMapID errors and the map is blank. MapMemory.lua `FixBlankMap` (first thing in `Restore`, runs on map open regardless of `mapRemember`, not in combat): if the shown map isn't `Drawable`, `DrawableNear` tries map-group floors, child maps, then parents; else `P13TweaksDB.mapLastPlayerMap` (last drawable map you stood on, updated on zone events). Diagnostics: `P13TweaksDB.mapFallbackLog` = { at, map, tried = {"id+"/"id-"}, found, lastOutdoor }. Not a dungeon map, just a usable one: SFK will likely show Silverpine. NOT tested in game.

## v0.35.28 (2026-12-08) - hunter Class rows reordered
- User: "Put pet trainer below ammo". Character > Class hunter rows are now Trainer, Ammo, Pet trainer, Pet (with Stable). NOT tested in game; /reload is enough.

## v0.35.27 (2026-12-08) - "Stable" mark on the hunter Pet row
- User: "In class next to pet for hunters have a mark for the place you can store your pet". Character > Class, Pet row (pet out, or "No pet out." from level 10) now has a "Stable" button: `ns.GuideToNpc("STABLE", "Stable master")`. ProfCap.lua `BuildTrainers` gives NPCs key "STABLE" by QuestieDB npcFlags `STABLEMASTER` or title "stable master" (own faction only, as for the other kinds). NOT tested in game; /reload is enough.

## v0.35.26 (2026-12-08) - map memory never reopens a broken map
- After 0.35.24's bad SetMapID, MapMemory saved that map (mapState.mapID = 310 in WTF) and re-opened it on every map open: same Blizzard `'layers' nil` error from MapMemory.lua:71, plus Questie `QuestieMap.lua:260 'mapInfo' nil` x43 (Questie can't scale pins on a map with no MapInfo). `Drawable(uiMap)` (GetMapInfo non-nil + GetMapArtLayers non-empty) now gates Save and both SetMapID calls in Restore; same check in MapDungeonQuests. NOT tested in game.

## v0.35.25 (2026-12-08) - run counts removed; picker map jump fixed
- User: "Get rid of the run count then if it cannot be pulled from game data". Everything from 0.35.21/0.35.22 is gone: option `dungeonRunCounts` (also from Options.lua LAYOUT), the GUID/instance tracker, picker "3x" text and tooltip line, button text/tooltip/auto-width. Nothing was ever saved (`dungeonRuns` never written). Don't bring it back unless a real game source for past runs turns up.
- 0.35.24's picker click crashed in Blizzard's map code (`MapCanvas_ScrollContainerMixin.lua:487 'layers' nil` from `SetMapID`): the dungeon's ZoneDB map had no art. Now `ENTRANCE_AREA` (dungeon key -> classic AreaTable zone id of its entrance, e.g. DM 40 Westfall, BRD/BRS/MC/BWL 46 Burning Steppes) is tried first, then the dungeon's own areas; a map is only used if `C_Map.GetMapArtLayers` returns layers (`Drawable`). Forever's own dungeons (HOT, ROL, EXCAV, DALA) have no entrance entry. NOT tested in game.

## v0.35.24 (2026-12-08) - picking a dungeon shows it on the map
- User: "Clicking on the dungeon in the dungeon picker should navigate the map to that dungeon". `ShowDungeonOnMap(d)`: uiMap of the first of `d.areas` found in `ns.LoadAreaMap()` (QuestieDB ZoneDB), then its parent if that's a Zone map (the zone with the entrance); `WorldMapFrame:SetMapID`, or `OpenWorldMap` if the map is closed (picker opened from /p13). Skipped in combat. Forever's own dungeons may have no ZoneDB map: prints "Don't know where X is". NOT tested in game.
- Run counts showing 0: the WTF file (saved 2026-12-08 09:44) has no `dungeonRuns` table at all, so no run has been counted since 0.35.21; earlier runs can't be known (no history). Open: user may want to enter past counts by hand.

## v0.35.23 (2026-12-08) - dungeon quests filtered by faction
- User: dungeon quests you can pick up should depend on Horde / Alliance. `OtherFaction(lib, qid)` in `MapDungeonQuests.lua`, checked first in `PermanentlyBlocked` (so for the dungeon quest and its lead-up step): blocked if `requiredRaces` holds only the other faction's race bits (`ALLIANCE_RACES` / `HORDE_RACES`, classic + TBC races), or if every startedBy giver is an NPC whose `friendlyToFaction` lacks your faction (quests also started by objects/items are kept). Such quests count as "not for you". Before, only your exact race bit was tested, and quests with no race mask but other-faction givers were counted (and got no pin, since QuestGiverPoints already drops hostile NPCs). NOT tested in game; /reload is enough.

## v0.35.22 (2026-12-08) - run count on the world map Dungeon button
- User: "show how many times you've beaten that dungeon on the map button". `UpdateButton` in `MapDungeonQuests.lua` appends the picked dungeon's run count in blue ("Deadmines 4 3x", only when > 0) and the button tooltip says "Run N times on this character". Button widens to fit its text (min 112). Refreshes when the map opens. Counts runs entered (new instance copy), not boss kills. NOT tested in game; /reload is enough.

## v0.35.21 (2026-12-07) - dungeon run counts per character
- User: show how many times you've done each dungeon next to it on the map, per character. In `MapDungeonQuests.lua`: option `dungeonRunCounts` (Map > Dungeon quests, default on). Saved in `P13TweaksDB.dungeonRuns[Name-Realm] = { n = {key=count}, last = {key={uid,t}} }`. Shown as "Name  lvl  3x" (blue) in the Dungeon picker rows + a tooltip line.
- Dungeon from `GetInstanceInfo` instance id (`KEY_OF_INSTANCE`, classic ids) else by name (Forever's own dungeons). New run = a new instance copy: zone UID (5th field) from creature GUIDs on nameplate/target/mouseover. If no GUID is readable (secret) in 90 s or you leave first: same run if last visit < 1 h ago. Untested in game; counts start from this version (no history).

## v0.35.6 - v0.35.20 (2026-12-07) - Leveling plan overhaul (Sarene-Ashe, Undead priest 9-11), shift-click skull, level log always on
Test character this session: **Sarene-Ashe** (Horde Undead priest, Tirisfal/Silverpine/Undercity). Snapshots read with lupa from WTF (scratchpad snapls.py / snapdump.py; QuestieDB JSON via tools/questie_extract.py). Only the plan *output* was verified from snapshots; nothing else tested in game.
- **0.35.6 Level log**: always records (option `levelLog` removed, "Level log" section gone from Progression tab).
- **0.35.7 Plan window title**: header button sized to the goal text (`SetHeader`); the rest of the title row and dragging the text move the window.
- **0.35.8 / 0.35.14 / 0.35.17 Abandon + hand-in-later markers** (option `levelPlanAbandon`, Progression > Leveling plan): unfinished log quests the plan doesn't use before the goal (not "kept for later") get a red X in the title row (tooltip list, click opens quest log) and in the Mainline quest log (texture left of `button.Text`, via `hooksecurefunc("QuestLogQuests_Update")`; tooltip line via `EventRegistry "QuestMapLogTitleButton.OnEnter"`). FINISHED quests are never X'd: yellow ? (ActiveQuestIcon) right-aligned left of the X, tooltip with hand-in NPC + zone (`ns.ReadyHandIns`), XP and why not now.
- **0.35.9-10 Shift-click skull** (new `Features/ShiftSkull.lua`, option `shiftSkull`, Combat > Group): SetRaidTarget is protected on Forever (0.35.9 got ADDON_ACTION_BLOCKED). Now a SecureActionButton (`type-enemy = raidtarget`, `harmbutton = enemy`, unit mouseover, marker 8, toggle, useOnKeyDown) bound with `SetOverrideBindingClick(SHIFT-BUTTON1)`, applied out of combat. Unconfirmed that SHIFT-BUTTON1 binds; fallback offered: shift-middle-click.
- **0.35.11 Stay local**: plans compared on time-to-goal (`endState.goalMinutes`), not whole-batch time. Other-continent plan must be < `AWAY_BIAS` 0.75 x home, hands in finished quests on the way to the dock (`HANDIN_DETOUR` 600 yd), and is charged the trip back if it strands planned log quests (`ns.UnfinishedLogQuestsOn`). Other-zone batches must beat the best same-zone batch by `ZONE_BIAS` 1.3.
- **0.35.12 One line per objective**: "complete" tasks carry `what`; `Objective(q, what)` gives that objective's tick/count; waypoint walks objective to objective; quest name only on the first line.
- **0.35.13 Finish what you started**: `COMMIT` 0.5 x XP x progress bonus for log quests (progress from FitToLog). Started quests still left out but finishable in <= `LEFTOVER_S` 180 s from a plan stop get a grey optional "Optional: finish X" line (`task.leftover`).
- **0.35.15 Mobs are the last resort** (user rule): `QUEST_FIRST` 0.6 lowers the quest bar; when nothing passes, the plan grinds ONE level via `ns.GenerateGrindPlan` (waits on its ticker, 30 s give-up) and looks for quests again (it used to stop and grind to the goal). `diag.noQuests`.
- **0.35.16 / 0.35.18 Danger fix**: snapshot diagnostics (`diag.rejected[L]` = 25 nearest quests + `WhyNot`; `diag.buildFail`) showed every Brill/Undercity/Sepulcher quest rejected for "level 63/35/18 mobs" - Forever event NPCs (lvl 60 Harvest Golem V000-A near Brill, Fallen Hero) near givers. Danger now only at objective areas, and a level must have >= `DANGER_MIN` 3 spawns in the 3x3 cells. Verified: Sarene's 10->15 home plan became all quests.
- **0.35.19**: follow-ups unlocked by a hand-in at the same NPC (within HANDIN_NEAR) are taken on the spot (Route, `unlocks`, if worth the bar); a planned quest finished before its step replans once (`quest.earlySeen`); a later step's finished hand-in within `EARLY_NEAR` 80 yd is shown in the current step (display only).
- **0.35.20**: holiday / world-event quests skipped (`EVENT_SORTS`, QuestieDB zoneOrSort; "Investigate the Scourge of the Undercity" is Scourge Invasion -368 with no giver outside the event).
- **Open / agreed next**: (1) value quest chains as one unit (full chain XP vs time) instead of ChainBonus's 1/3 x 3-deep; (2) level look-ahead inside a batch (quests up to ~2 levels ahead once earlier stops would ding you); (3) count kills of a mob once across quests whose mob lists only partly overlap (killed key is the exact mob set today). User declined terrain/path modelling ("Those things are fine").

## v0.35.3 - v0.35.5 (2026-12-06) - Farming map toggles on the tab; fixed window width
- User: "put the show farm information for the map in the farm section of p13 menu". The three map checkboxes (survey overlay, shade visited squares, wealth heatmap) moved from the Farming tab's Options sub-page to a "Map" section at the top of the Farming tab (Options.lua LAYOUT). They are registered options `farmShowMap` / `farmShowGrid` / `farmWealthHeat` (Farm/Core.lua `MAP_OPTIONS`) that mirror `P13TweaksDB.farm.showMap/showGrid/wealthHeat`: copied from the farm data at load, written back in onChange. `/p13 farm map|grid` go through `ns:Set` so the checkboxes follow.
- 0.35.4: the farm page was drawn over those checkboxes (user screenshot). `ns.customPages.farm(parent, top)` now passes `top` to `Build`, which anchors the farm page below them.
- 0.35.5: user: "Don't have the p13 menu switch sizes as you change tabs. Keep the size for Farming tab for now". The window is always the widest tab's width (Farming, 620). Plain tabs stretch to it (options still 470 wide, scrollbar at the right edge); custom pages (Character, Progression, Rotation) keep their own width.
- Side note: the user's "game says b when I press Q" was a stray `b` line in their account-wide Food macro, fixed by them in /macro. Not an addon bug.
- NOT tested in game; /reload is enough.

## v0.35.2 (2026-12-06) - new "Misc" tab; Reminders moved there
- User: "Create a section of the p13 panel for 'Misc' where we will put stuff I want but don't have a place for yet", then move Character's Reminders into it. New last tab "Misc" (icon INV_Misc_Gear_01) in Options.lua LAYOUT, holding the "Reminders" section (`charProgressNotify`, `charProgressTooltip`, `charProgressStatTags`). Character tab now has no option sections, only its page. Future homeless options go in Misc.
- Only Options.lua changed; /reload is enough. NOT tested in game.

## v0.35.1 (2026-12-06) - Progression section starts at "Do this now"
- User: "Under progression, the character's name and info associated with that can go." Removed from CharProgress Refresh: the name/level/race/class/faction line, "Can be: <roles>" and the "Talent points: a / b / c (mostly X) N unspent!" line. Unspent points still show in "Do this now" and the Class section. NOT tested in game; /reload is enough.

## v0.35.0 (2026-12-06) - Character Progression merged into Character
- User: "Merge Character Progression in to Character". The "Character Progression" tab is gone; its whole page is now the **Progression** section of the Character tab (foldable, movable with Edit order like Class / Food & drink / Gear / Professions). Default order: Class, Progression, Food & drink, Gear, Professions; a saved order without it gets it right after Class (`SectionOrder` now inserts missing ids after their DEFAULT_ORDER predecessor). Fold state `Picks().progressFolded`.
- How: CharProgress.lua no longer has `ns.customPages.charProgress`. `ns.CharProgressDraw(holder, width)` draws the old page into a frame inside Character's scrolling content and returns its height; Character.lua `RefreshProgress` places it. A CharProgress refresh started by its own events/buttons calls `ns.RefreshCharacter()` instead (flag `drawingForHost`), so sections below move with its height. Header summary from `ns.charProgressTodo` ("N things to do now" / "nothing urgent").
- Its three options (`charProgressNotify`, `charProgressTooltip`, `charProgressStatTags`) are now a "Reminders" section at the top of the Character tab. `/p13 build` opens Character. Chat texts and tooltips say "/p13 > Character".
- Overlap left as is (user to decide): Character's Class section and Progression both show the talent plan / unspent points / trainer.
- NOT tested in game. No new files: /reload is enough.

## v0.34.0 (2026-12-06) - Farming fully adopted: no more "0xFarm"
- User: "0xfarm shouldn't be a thing any longer, everything should be adopted by p13tweaks". Chose: farm screens inside the /p13 Farming tab; delete the old leftovers.
- **Farming tab**: the old farm window's pages (Zone / Wealth / Options / mob page) are now the tab's content (`ns.customPages.farm` in Farm/UI.lua, built the first time the tab shows, since ns.DB isn't ready when /p13's window is made). Options.lua LAYOUT tabs can have `width`; the window widens to 150+620 on Farming and goes back on other tabs. `ns.ToggleUI` opens /p13 on Farming (shift-click P13 minimap button, right-click the tracker, `/p13 farm`). Farm/P13Page.lua deleted.
- **Names**: chat lines now use the P13Tweaks prefix; tracker title and map legend say "Farming"; frames are P13FarmGuide / P13FarmConfirm / P13FarmExport (confirm and export at FULLSCREEN_DIALOG, above /p13); `/0xfarm` and `/oxf` replaced by `/p13 farm [zone|drops|export|map|grid|announce|reset]`; Auctionator caller "P13Tweaks".
- **Data**: `P13TweaksDB.farm` (was global OxFarmDB) and `P13TweaksDB.farmArchives` (was OxFarmArchives); .toc SavedVariables is just P13TweaksDB again. The saved file was rewritten with the game closed and checked with Lua 5.1 (all 154 P13 keys identical, farm and archives identical, 2010 kills). Core.lua still moves leftover OxFarm globals if any exist. Backup: `P13Tweaks.lua.pre-farm-migrate`.
- **Deleted** (user OK'd): WTF `0xFarm.lua`, `.bak`, `.pre-farm-merge`. The Desktop 0xFarm folders were already gone.
- Farm/HANDOFF.md rewritten as the farming handoff. Full game restart needed (toc changed). NOT tested in game.

## v0.33.1 (2026-12-06) - One minimap button
- User: "it still has its own minimap button". 0xFarm's "0x" minimap button is gone (Farm/Minimap.lua deleted, option `farmMinimapButton` removed). Shift-click on the P13 minimap button opens the 0xFarm window (tooltip says so); the farm map overlay is switched in the 0xFarm window's Options tab. /p13 > Farming now only has the explanation and the "Open the 0xFarm window" button. `OxFarmDB.minimapAngle` is left unused in the saved data. NOT tested in game.

## v0.33.0 (2026-12-06) - 0xFarm merged into P13Tweaks (code and saved data)
- User: "merge everything including the data into this project; the git repo may not need to keep the actual data but I would like it imported". This reverses the 0.31.129 split: farming lives in P13Tweaks again, as the 0xFarm module.
- **Code**: all 16 Lua files of the standalone 0xFarm addon (v0.35.2, Desktop\0xFarm, never in git) copied unchanged into **Farm/** and loaded from both .toc files after Features\MinimapButton.lua, in 0xFarm's own order. No `ns.` name collides with P13Tweaks (checked: 105 vs 92 names, none shared). Only changes: texture paths now `Interface\AddOns\P13Tweaks\Media\` (Media/Dot.tga added; Blob.tga was byte-identical), and the "0x" minimap button can be hidden (removed altogether in 0.33.1).
- **Farm/HANDOFF.md** is 0xFarm's own handoff (files, Forever quirks, the user's UI preferences for it, open items), updated for the merge. Read it before working on farming.
- **/p13 > Farming** tab (Farm/P13Page.lua): option `farmMinimapButton` (default on) and an "Open the 0xFarm window" button. 0xFarm keeps its own window, slash commands (`/0xfarm`, `/oxf`), chat prefix and options.
- **Saved data**: `## SavedVariables: P13TweaksDB, OxFarmDB, OxFarmArchives`. The contents of `WTF\...\SavedVariables\0xFarm.lua` (5 MB: 2002 kills, ~265k table entries) were appended to `P13Tweaks.lua` while the game was closed; checked with Lua 5.1 that both files load to the same OxFarmDB. Backups next to them: `P13Tweaks.lua.pre-farm-merge`, `0xFarm.lua.pre-farm-merge`. The data is not in git (it lives in WTF).
- The junction `_forever_\Interface\AddOns\0xFarm` was removed (only the link; Desktop\0xFarm is untouched), so the old addon can't load alongside and fight over OxFarmDB.
- Needs a **full game restart** (new files and SavedVariables line). NOT tested in game.

## v0.32.1 (2026-12-05) - Rotation: mob-health learner skips secret values
- In-game error `Rotation.lua:322: attempt to compare local 'hp' (a secret number value...)` from NAME_PLATE_UNIT_ADDED in combat. `NoteMob` now skips when UnitLevel, UnitHealthMax or UnitGUID is a secret value (`issecretvalue`, same pattern as SpellReady/SlotReady). The mob is learned next time it's seen out of combat. Not tested in game.

## v0.32.0 (2026-12-05) - Rotation tab: fastest kill of a same-level mob
NOT tested in game. Solver tested offline with lupa; both Lua files load.
- User asked for skill rotations: they give class and level, the addon gives the button order. Decisions: fastest kill of a same-level normal mob; no gear (base stats; the equipped weapon is counted because melee abilities need one); in-game /p13 panel; **trainer spells only** (no talents, no runes, since the user has heard nothing about runes on Forever even though rune spells are in the client files).
- **tools/db2.py**: CASC + WDC5 DB2 reader (multi-section string offsets, pallet/common data, zero-filled encrypted chunks). Needs WoWDBDefs .dbd files in a folder outside the repo. File IDs come from the community listfile.
- **tools/gen_rotation_data.py** `<dbd folder>` writes **Features/RotationData.lua**: every class damage spell rank with learn level, damage, scaling, cast time, channel, gcd, cooldown, cost, forms, weapon needs and effects. Talents are excluded by Talent/TraitDefinition id and name.
- **Features/Rotation.lua**: beam-search solver (`ns.RotationSolve`) over average damage with mana/rage/energy/combo points, swings, DoTs, cooldowns and Execute range. Panel `ns.customPages.rotation` (Rotation tab, `/p13 rotation`) has a class button (right-click goes back), a level box, a mob health box and "Use my target". Mob health is learned from targets, mouseover and nameplates into `P13TweaksDB.mobHP` (option `rotationMobHP`), because QuestieDB's health fields are empty.
- Limits (shown in the panel): no crits, misses or armour; pets, seals/Judgement, druid cat/bear forms and non-Battle stances aren't counted; stats only for your own class at your own level; race isn't a choice.
- Offline samples at L20 vs 600 HP: shaman 12.4 s, priest 16 s, mage 16.5 s, druid 18.5 s, hunter 22.4 s, warlock 28 s, paladin 37.4 s.
- **Next**: the user tries the tab in game. Check weapon detection, the stat numbers and whether the press order makes sense; read P13TweaksDB from the WTF file if something's off.

# Earlier (2026-12-04, v0.31.135)

## v0.31.124 - v0.31.135 (2026-12-04) - Leveling plan benchmarked on Myrrah; farming removed; gear tooltip fixes
None of this is tested in game beyond snapshots the user took; every changed file passes a Lua 5.1 loadstring check.
- **Recalculate** (0.31.124): "Recalculate from here" at the bottom of the plan title's menu, and `/p13 plan recalc`.
- **Benchmark** vs Claude's own route for Myrrah-Novus (Horde hunter 30->31, snapshots in WTF). Snapshot now saves the addon's plan (`ns.LevelPlanDump`: steps, questDiag/awayDiag = why log quests were dropped, awaySteps).
- **Other continents** (0.31.126): plans also from the far end of each zeppelin/boat (QuestieDB "Zeppelin Master"/"Shipmaster" NPCs -> ProfCap "DOCK" key; ~4 min crossing) and the hearthstone if the inn is in a city; the away plan wins if >= 10% faster and starts with a "Travel to ..." step. Alliance boats have no master NPC = not covered. Hearth on cooldown at plan time is never used later (no replan).
- **Log quests**: need a grind-beating XP rate and pass the danger check (0.31.130; Stranglethorn plan had sent a 30 to Vile Reef elites); start may be on another continent (0.31.128); a COMPLETE quest with an unsourced item (The Lost Pages) is handed in, not dropped (0.31.131); a quest that becomes ready without being planned triggers one replan (0.31.132, `quest.readySeen`).
- **Grind kill count** is live from current XP + rested (0.31.130).
- **Quests vs grinding** (0.31.135): each quest used to need to beat grinding alone INCLUDING the walk from you, while grinding's walk wasn't charged -> from a city nothing qualified. Now quests are judged where they are; the trip is charged to the whole batch (20 seeds). After it, Myrrah's 31->32 plan from Thunder Bluff = Desolace: Bodyguard for Hire, Alliance Relations, Sceptre of Light, then ~222 Burning Blade kills.
- **Open, offered to user, not done**: allow non-elite mobs up to L+3 (now L+2) - most Desolace 33-35 quests are skipped as too hard. Kodo Roundup (use item) and Magram/Gelkis rep quests aren't modelled. Drop-quest mob choice ignores XP per kill. No flight paths.
- **Trainer visits removed** (0.31.127) from both planners at the user's request ("we'll add them later"); milestones stay as goal choices only.
- **Farming suite removed** (0.31.129): FarmSession/FarmHeat/FarmLog deleted, Farming tab gone; farming now lives in the 0xFarm addon. Fishing stays in P13Tweaks. Old farm data left in SavedVariables.
- **Gear tooltips** (CharProgress.lua): a stat any of your talent trees uses is "a little", never "useless" (spell damage on a druid); "+2321%" replaced by "big upgrade - your <slot> has almost nothing for this"; "+1.0% crit" now parsed (pattern `[%d%.]+`) and printed percentages win over GetItemStats (which gives RATING on Forever: 10 rating = 0.714%, so 1% = 14 rating - this was the "-86%" gloves bug).
- **Stat checks** (0.31.134): `/p13 snapshot` also appends stats to `P13TweaksDB.statChecks` (last 20). Still needed: one snapshot in Fletcher's Gloves vs Shredder Operating Gloves (same Aspect) to measure Agility->crit and fix the hunter CRIT weight (looks too low).
- Questie, not P13, decides whether grey quests show on the map (Questie options > "Which available quests should be displayed").

## v0.31.123 (2026-12-04) - Profession quests left out (toggle)
- User: "Don't include professions quest for now, or at least have them toggleable." New option `levelPlanProfQuests` (default off) - /p13 > Progression > Leveling plan, and a checkbox "Include profession quests" in the plan title's menu; changing it replans.
- `IsProfessionQuest` (LevelPlanQuests.lua): requiredSkill set, or zoneOrSort a profession sort (-24 herbalism, -101 fishing, -121, -181, -182, -201, -264, -304 cooking, -324 first aid, -371, -373), or not class-restricted and finished by an NPC with the trainer flag (16) - catches "Camping 101: Cooking" (sort -666 = Forever's camping category, shared with The Great Outdoors, which stays; no skill; ends at Tomas, flags 17). Quests already in your log are still planned. Harness: none in the level-6->10 plan (~93 min) or 1->6 (~47 min); with the option on, Camping 101: Cooking returns. Not tested in game.

## v0.31.122 (2026-12-04) - Objective lines: quest name, no repeats
- User screenshot (bad.png): Rare Books line showed "(still to do: 0/1 Geomancy...; 0/1 Arcane Explainer...)" - Forever writes one-time objective text count-first ("0/1 Name"), and the items were already named in the line. `Progress(q, lineText)` strips the count at either end and skips unfinished one-time objectives the line already names (only unnamed ones, like Great Outdoors' Boosted Rest, are spelled out). Generated "complete" lines now start with the quest name in gold ("Slimy Menace: Kill 7 Murloc; ..."). Not tested in game.

## v0.31.121 (2026-12-04) - Plan notices when you're off its pace
- User asked how often the plan recalculates (thinking of a level-60 goal); said yes to two fixes.
- LevelPlanQuests.lua: "accept" tasks carry `level` = the quest's requiredLevel (when > 1) - the window already shows "(needs level N)" in red for any non-"level" task while you're below it. Tasks carry `expL` (simulated level at that point) and steps `expect` (level when the step starts; training steps too).
- LevelPlan.lua `Update`: besides the earlier triggers, the quest plan is worked out again (still max every 10 s) when your level is 2+ away from the current step's `expect`, or when the current step's first unfinished required line is taking a quest you're too low for (only the first unfinished line, since earlier hand-ins in the step can level you first). After a replan `expect` starts from your real level, so it doesn't loop. Harness shows expected levels 6 -> 7 -> 8 -> 9 over the level-6 plan. Not tested in game.
- Still open for long goals: one continent, no boats/zeppelins/flight paths; 80-round cap then mobs.

## v0.31.120 (2026-12-04) - One-time objectives in words, not "1/1, 0/1"
- User screenshot (numbers.png): "Use the Basic Campfire (1/1, 0/1)" - The Great Outdoors has two one-time objectives (sit by the fire = done, get Boosted Rest = not yet). `Progress` (LevelPlan.lua): counted objectives (need > 1) still show "3/8"; one-time ones show nothing once done and, when the quest has several objectives, the unfinished ones' own game text without its trailing "x/1": "(still to do: <text>)". Not tested in game (exact Forever objective wording unseen).

## v0.31.119 (2026-12-04) - Same spot = same step
- User: two things at Sam Sarsaparilla were in two steps; condense if logical. Steps came from each batch separately and split talk vs. objective lines. `AddSteps` (LevelPlanQuests.lua) now keeps filling the current step across batches; a new step starts only when the line kind changes (talk <-> objective) AND it's more than `SAME_SPOT` (30 yd) from the previous line, or at 8 lines, or after a training step. Mixed steps are titled "Talk to <people>". Harness: step 2 of the level-6 plan = Farley hand-in, Sam hand-in, take Great Outdoors, campfire, hand in, take Jason's and Lee's quests; plan went 33 -> 31 steps, same route. Not tested in game.

## v0.31.118 (2026-12-04) - Hand in what's right here first
- User asked why the plan didn't have them turn in one of their quests (likely The Adventurer at Sam, next to the inn). Cause: it was in the first batch, but that batch loops out (Crystal Lake / Fargodeep) and comes back past Sam, so handing in now or later walked the same - the route shortener left it for later.
- LevelPlanQuests.lua: (1) at the start of every round, finished quests whose hand-in is within `HANDIN_NEAR` (150 yd) are a round of their own, so what they unlock (Sam's The Great Outdoors) is seen by the next round; (2) in `Route`, any stop within 150 yd (take, objective, hand-in) is done first, nearest first, before the rest is ordered/improved; (3) `Improve` minimises `Cost` = walk + 3 yd per position of each hand-in (ties go to handing in early). Harness: level-6 plan now goes train -> Farley + Sam hand-ins -> take Great Outdoors -> campfire -> hand in -> Crystal Lake...; still ~89 min to 10; fresh 1->6 ~45 min. Not tested in game.

## v0.31.117 (2026-12-04) - Plan window didn't come back
- User: "The window doesn't reappear for me to pick a goal". Potion Accident's saved `levelPlanChars` had no goal and no `opened` (the old default came from the deleted hand plan), so `Goal()` returned nil and the window stayed hidden. `Goal()` now always defaults to the next class milestone (or next level) below max level, so the window shows on any leveling character while "Show the leveling plan" is on. `/p13 plan` also calls Update() itself (ns:Set with an unchanged value doesn't run onChange, so the command did nothing). Not tested in game.

## v0.31.116 (2026-12-04) - Quest plans generated in game for any character (no hand-written plans)
- User: "I'm worried we are going to create a bespoke plan for this particular character. Instead I'd like it to be dynamically generated." The hand-written Northshire plan (`ns.LevelPlans`) is gone; `LevelPlanData.lua` keeps only `ns.LevelMilestones` + the step/task format notes.
- New `Features/LevelPlanQuests.lua`: `ns.GenerateQuestPlan(args, done)` (coroutine on a C_Timer ticker; `Breathe()` yields every ~8 ms; no pcall around Plan). In game it reads `LibQuestieDB.Quest/Npc/Item/Object.Get`, `Support.Get("QuestXP").db` (Forever-measured XP; fallback questLevel x 80) and `Support.Get("QuestieClassicItemDrops").wowheadData` (string -> loadstring, once; unknown rate = 60%).
  - Candidate quests: requiredLevel <= goal, questLevel in [level-9, goal+3], not done, race/class bits (`requiredRaces % 2^32`, classID bit), not repeatable (specialFlags & 1), no requiredMinRep, requiredSkill from GetProfessions, requiredSpell. Model = start/finish points, objective areas (kill / use object / item from mobs or objects / triggerEnd), counts parsed from objectivesText ("Bring 8 Torn Murloc Fins"). Kill-credit, reputation and spell objectives aren't modelled (quest skipped). Item-start quests: never planned until you have the item; kills of their dropping mobs add an optional hint line "If you get a X, right-click it".
  - Positions: QuestieDB zone -> uiMap (`ns.LoadAreaMap`) -> world yards via a per-map affine transform (3 GetWorldPosFromMapPos calls per map). Areas = 250-yd cells; for objectives the chosen cell is the one with enough spawns (capped at 8) closest to the quest's giver, not the zone's biggest herd.
  - Friendliness: QuestieDB friendlyToFaction "AH" = neutral (wolves, boars) = attackable; only own-faction-only or npcFlags NPCs are "talk to" objectives. Same fix in LevelPlanGrind.lua (it was skipping all neutral beasts).
  - Danger: grid (35 yd) of hostile NPCs' max level (+3 for elites) on the continent; a quest whose places are > level+3 is out; also kill targets > level+2, bosses, elites above your level.
  - Quest log: in-log quests use the game's own objective counts (`C_QuestLog.GetQuestObjectives`, matched by name); complete ones are just hand-ins.
  - Each round: score every available quest solo (XP + a third of the XP of follow-ups/unlocked quests it opens, if plannable here) / time (walk 7 yd/s, 20 s per kill, 6 s per pickup, 5 s per talk); keep those >= 0.6 x grind rate; build a batch around each of the top 12 (near start/areas/finish), route it and take the best XP/s batch. Then "on the way": other quests whose every stop is within 450 yd of a stop the batch already makes are added if their marginal XP/s >= max(half the batch's real XP/s, full grind rate) - catches breadcrumbs like Rest and Relaxation. Route = nearest ready stop, then (final route only) or-opt moves of 1-3 stops keeping each quest's take -> objectives -> hand in order. Repeats until the goal or nothing beats grinding (then LevelPlanGrind carries on from where the quests end).
  - Training: a milestone already reached but not trained (by `levelPlanChars.trained` max) comes first; new milestones train after the batch that reaches them if a trainer is within 500 yd, else after the next batch at the latest; the goal always ends at a trainer. `ns.NearestTrainer` now exported from LevelPlanGrind.lua.
  - Steps: a batch's tasks split into "Talk to <NPCs>" and field steps titled by quest names, max 8 lines.
- LevelPlan.lua: no HandPlan/groups. `Goal()` = picked goal while above your level, else the next milestone (or next level), once the plan was used on the character. Quest plan key = goal:continent:gen (not position/level). `quest.gen` bumps (max every 10 s) when all steps are done below the goal, or a QUEST_ACCEPTED quest isn't in the plan, or a planned quest left the log without being done (abandoned). Train tasks: done when any class trainer was opened at that level (`TrainedLevel()`); TRAINER_SHOW ignores profession trainers (`IsTradeskillTrainer`).
- Tested outside the game: the real Lua files run in Lua 5.1 (lupa) with QuestieDB data from the install and WoW API stand-ins (scratchpad harness.py). Human Mage from level 1 -> 6: ~44 min, Frostbolt at Khelden, Fire Blast at Zaldimar, book hint on the vermin. From Potion Accident's level-6 snapshot -> 10: Fire Blast first, Goldshire loops, Fargodeep, Westbrook + gnoll bounty, Stonefield chain, east Elwynn loop (Thomas chain, Downstream, Bundle of Trouble, Red Linen, Azora), Polymorph and Frost Nova at Zaldimar, ~89 min. Syntax also checked with luaparser. NOT tested in game; new file = full restart.
- Known weak spots: greedy batch choice (e.g. a fresh run walks back north for Skirmish at Echo Ridge after reaching Goldshire); one continent only (no boats/flight paths); timings are estimates.

## v0.31.115 (2026-12-04) - Plan window vanished at the default goal's level
- User: "The leveling plan window went away" on reaching 6. `Goal()` only used the quest plan's default goal while below its level, so at 6 there was no goal -> hidden, though the last hand-ins and training were still open. Now: at/after the level, the default goal still counts while any plan step is unfinished; and whenever the default is used it's saved as `levelPlanChars[char].goal`, so finishing shows "Goal reached! Click the title..." rather than disappearing.
- Potion Accident snapshot at level 6 (584/3600 - classic XP table holds): all 20 planned Northshire quests done; Rest and Relaxation + The Adventurer complete in log, Great Outdoors not taken, Zaldimar not visited. ~1,000 XP ahead of the simulation (uncounted kills en route; Herbalism 3/75 - gathering XP on Forever unconfirmed). Also has Book Return (91775) and The Fargodeep Mine (62). Offered: a data-built Goldshire 6->10 quest plan; user hasn't picked a default goal (8 or 10) yet.

## v0.31.114 (2026-12-04) - Level log starts over for a recreated character
- User deleted and remade Potion Accident; the Level Log still had the old one's levels 1-7 from 3 days earlier, so today's times were never written (it keeps the first time per level). `ForgetIfRecreated` (LevelLog.lua, on PLAYER_LOGIN when the option is on): a logged level above the current level, or a different class, wipes that character's entry and prints a note. Times before the fix are lost; from the next login she's logged as "first seen" at her current level. Not tested in game.
- Potion Accident reached level 6 on the Northshire plan (user report, 2026-12-04). Snapshot not yet retaken.

## v0.31.113 (2026-12-04) - XP top-up before training
- User said yes to the top-up. `StepLines(step, isCurrent)` (LevelPlan.lua): on the current step, when a "train" task needs a level you don't have and every other required line in the step is done, it asks `ns.GenerateGrindPlan{..., noTrain = true}` (new flag: no trainer stops) for mob lines from your position up to that level and shows them just above the train line (display only; not added to step.tasks, so step completion is unchanged). Key = level:target:continent; cleared on level-up. Covers the book never dropping (~1,000 XP short at Goldshire), missed quests, deaths. Not tested in game.

## v0.31.112 (2026-12-04) - Drop-dependent lines no longer look optional
- User: "optional" was confusing - the book chain is expected (its ~1,000 XP is in the plan's level timings). In code `optional` now only means "depends on a drop, can't block a step"; the window draws those lines white like the rest. Open question offered to user: add a "kill X until level N" top-up line when a train step needs a level you don't have yet (e.g. the book never dropped, ~1,000 XP short by Goldshire).

## v0.31.111 (2026-12-04) - Optional book chain: hidden until started, then normal
- User asked why some lines were grey "(if you have it)" - they had the book. Optional tasks now carry `group = "book"`; `RefreshGroups` marks a group active when any of its quests is in the log or done, or its `item` is in the bags. Active: shown and counted like normal tasks (`IsOptional`). Inactive: hidden (`IsHidden`) except the item-starter line. The "(if you have it)" suffix is gone.

## v0.31.110 (2026-12-04) - Plan title shows only the goal
- User: no need to show "Quests + mobs" / "Mobs only" in the window - less clutter. Title is just the goal ("Level 6 - Fire Blast"); the style stays ticked in the title's menu.

## v0.31.109 (2026-12-04) - Leveling plan: player-chosen goal and style; in-game mobs-only generator; item-start hint
- User wants players to choose the goal (default level 6) and how: "Quests + mobs" or "Mobs only". Click the plan window's title -> MenuUtil context menu: Goal (class milestones from `ns.LevelMilestones`, the quest plan's goal, next level, 10/15/20/30/40/50/60) and How. Saved per character in `P13TweaksDB.levelPlanChars[char].goal/.style`.
- Quests + mobs: the hand plan cut at the first step whose `reach` >= goal; past its end, mob steps start from `plan.endAt` (Goldshire) at `reach` level - or from the player once all quest steps are done. No hand plan for the character: mobs, with a note.
- New `Features/LevelPlanGrind.lua` (`ns.GenerateGrindPlan(args, done)`, coroutine on a C_Timer ticker): caches every hostile non-elite, non-critter (faction 31/188), no-npcFlags QuestieDB spawn on the player's continent in the level band, in world yards. Per level: 200-yd cells of mobs with maxLevel <= L+1 and minLevel > gray level, min 5 spawns; time = walk/7 + kills x (20 s + cell/sqrt(n)/7); rested XP halves the kills up to the pool. Consecutive levels in one spot merge into one step; milestone and goal levels add a "train" task at the nearest class trainer (`ns.GetTownNpcs("CLASS")`). Classic kill-XP formula and XP table (`ns.XP_NEED`, `ns.KillXP`). No pcall around Plan (it yields). Python prototype on Elwynn gave vermin -> workers -> Echo Ridge -> vineyard thugs -> Fargodeep -> Crystal Lake murlocs.
- Grind key = level:goal:continent:fromQuests (not position, so walking doesn't replan); PLAYER_LEVEL_UP and goal/style changes clear it.
- New task kind "level" (done at that level) and per-task `map`. "accept" tasks with `item` (Nibbled-On Book 247834) turn green "Right-click the <item> in your bags to start its quest" when it's in your bags (BAG_UPDATE_DELAYED refreshes) - user request.
- Window shows for: the matching hand plan's default goal while below it, or a picked goal; `/p13 plan` on any character opens it ("Click the title above to choose a goal"). Not tested in game; new file = full restart.

## v0.31.108 (2026-12-04) - Plan window: wrapped lines overlapped
- User screenshot (Desktop/ohno.png): "Get 8 Tough Wolf Meat from wolves around the abbey (1/8)" wrapped onto a second line that the next line was drawn over. Cause: text width came from anchors to the button's right edge, not resolved when GetStringHeight ran, so it measured one line. Line text, step title and header now have fixed widths (WIDTH - 20 / - 70). Counters confirmed working in game (1/8, 0/10). Not re-tested after the fix.

## v0.31.107 (2026-12-04) - Plan lines show live objective counts
- "complete" lines append the game's own counters from `C_QuestLog.GetQuestObjectives` ("(3/8)", or "(3/6, 0/1)" for several objectives; single 0/1 objectives show nothing). User asked about destroyed/banked items: the game's counter is what the hand-in checks (bags only), so it already goes down for those - deliberately not counting items ourselves. Refreshes on QUEST_LOG_UPDATE like the rest. Not tested in game.

## v0.31.106 (2026-12-04) - In-game leveling plan window
- User: "The addon isn't giving me any indication as to what to do" - the plan only existed in chat. New `Features/LevelPlanData.lua` (`ns.LevelPlans`: the hand-made Human Mage Northshire 1->6 plan, 13 steps, from the QuestieDB analysis; all 57 quest ID/name pairs checked against QuestieDB) and `Features/LevelPlan.lua` (window).
- State-based, no stored progress: each task is checked live - accept = on quest or completed, turnin = completed, complete = `C_QuestLog.IsComplete` or completed, train = spell known (`IsPlayerSpell`, Frostbolt 116) or that trainer's window opened at >= the level (`P13TweaksDB.levelPlanChars[char].trained[npcName]`, from TRAINER_SHOW). Current step = first with an unfinished non-optional task. Optional tasks (the Nibbled-On Book chain, which starts from a kobold drop with no known drop rate) never block.
- Window: header (title, step n/N, prev/next arrows to browse, close = turns option off), step title + milestone line, checklist; click a line = waypoint; auto waypoint (C_Map.SetUserWaypoint + supertrack) on the first unfinished task, required before optional. Hidden for characters with no matching plan and for finished-plan characters above level 8. Options `levelPlan`, `levelPlanWaypoint` (Progression > Leveling plan); `/p13 plan` toggles. Position in `P13TweaksDB.levelPlanPos`.
- Plan matching uses the race file name (`select(2, UnitRace)`). Not tested in game; new files = full client restart. Future: the "Generate Plan" generator fills the same `ns.LevelPlans` format.

## v0.31.105 (2026-12-04) - Character snapshot for leveling plans
- User OK'd a one-off snapshot (not tracking). New `Features/LevelSnapshot.lua` (both .toc files): /p13 > Progression > "Leveling plan" > [Save snapshot] button, or `/p13 snapshot`. Writes `P13TweaksDB.levelSnapshot["Name-Realm"]` = { t, version, class, race, faction, level, xp, xpMax, rested, money, map, x, y (0-100), zone, subzone, hearth, completed = {sorted quest IDs}, log = { {q, title, level, complete, objectives = { {text, type, n, of, done} } } }, professions, reputations }. Replaced on each press; user must /reload to flush to disk.
- Completed quests: `C_QuestLog.GetAllCompletedQuestIDs`, falling back to `GetQuestsCompleted` - which one Forever has is unconfirmed.
- Options.lua: new plain `button` option type (def.buttonText, buttonWidth, onClick, note() = grey text beside it, refreshed with the window).
- Plan direction from user: an in-addon "Generate Plan" towards a chosen goal (a level, a spell like Frostbolt, a pet...), with styles (quests vs mobs only, least walking, fastest), regenerated whenever they like. Testing order: Potion Accident first, then a more progressed character. Not tested in game; new file = full client restart.

## v0.31.104 (2026-12-04) - Leveling guide: data-driven route planning (recorder removed)
- Goal (user): a leveling guide that plans from ANY character state to the next "milestone" (important trainer unlock, or a chosen level), dynamic, and picks up new content. Must run without an LLM.
- User rejected the play-recording approach: they want routes worked out from the data itself (quests, unlock rules, race/class, mobs and their XP). A `Features/LevelRecorder.lua` was written (never committed) and then removed at their request; Core.lua clears any `P13TweaksDB.levelRec` it left behind.
- New `tools/questie_extract.py <outdir>`: unpacks QuestieDB's Forever data (baked into QuestieDB_Forever.toc as `## X-<Entity>-<id>-S/-<field>` base64 CBOR lines; ID lists zlib-compressed; chunked values "~N~") to quest/npc/object/item JSON. Own small CBOR decoder (no cbor2). Gotchas: Lua strings are CBOR byte strings (decode as UTF-8); positional tables with empty early slots (objectives, startedBy, spawns keyed 1..n) come out as dicts keyed "1".."n", not lists; requiredRaces has a 2^32 marker bit (mask with 0xFFFFFFFF; Human = 1, Alliance = 77); Mage class bit = 128. Runtime corrections are not applied (static ones are already baked in; Forever dynamic fixes checked by hand for the route quests - none apply).
- Quest XP: `QuestieDB/support/Forever/QuestXP/xpDB-traces.lua` = XP measured on Forever ({questLevel, xp}); drop %: `support/Forever/DropTables/classicItemDrops.lua`. XP per level and kill XP are classic values (formula 5L+45, zero-difference table) - not confirmed on Forever.
- First plan given to user (Human Mage "Potion Accident"): Northshire 1->4 (Frostbolt at Khelden Bremen), vineyard 4->5, Goldshire turn-ins to 6 at Sam Sarsaparilla (The Adventurer), train at Zaldimar Wefhellt. Simulated ~8,100 XP. Forever adds a Northshire book chain (91741 -> 92124 -> 91743 -> 91745 -> 91752 -> 91758 -> 91772 -> 91775 -> 91777) and Sam's camping quests (96627, 95998). Next: plan Goldshire 6 -> 10, then turn the method into the in-game planner.

## v0.31.103 (2026-12-04) - Druid missing from "any class" trainer list
- User: "Druid isn't on the list". Cause: `AllClasses` looped class IDs 1..`GetNumClasses()`, but IDs have gaps (Monk 10, Druid 11), so a 9-class game stopped at 9. Now tries IDs 1-30 (pcall'd, deduped by token), and the submenu only lists classes with trainers in QuestieDB (`BuildTrainers()` at menu open; usually already built by MinimapTownsfolk), so classes this game doesn't have stay hidden. Not tested in game.

## v0.31.102 (2026-12-04) - class trainers for teammates
- User: "search for class trainers by right clicking on the player portrait to help teammates". ProfCap.lua `BuildTrainers` now also stores every class's trainers (own faction) under `"CLASS:<TOKEN>"` (`ClassKey`; class list from `GetNumClasses`/`C_CreatureInfo.GetClassInfo`, via `AllClasses`). "hunter trainer" skips "demon hunter" titles.
- Own portrait (`MENU_UNIT_SELF`): new submenu "Mark closest Class Trainer (any class)", class-coloured, your own class left out (it already has its own button).
- Other players' portraits (`MENU_UNIT_PARTY`, `_RAID_PLAYER`, `_RAID`, `_PLAYER`, `_TARGET`, `_FOCUS`): "Mark closest <their class> Trainer" when the unit is a same-faction player who isn't you. Same `classTrainerMenu` option; tooltip updated. Not tested in game. Unsure which tags Forever's party/target frames actually use; if the item is missing on one of them, check that first.

## v0.31.101 (2026-12-03) - Professions header no longer shows the grey "Name level/max" summary
- User: the dropdown already shows each profession, so the header text was redundant. `RefreshProfs` (Character.lua) now calls `profs.header:Place(y)` with no summary (Place shows "" for nil). Other section headers keep their summaries. Not tested in game.

## v0.31.92 (2026-12-01) - "Mark closest <Class> Trainer" back in the portrait right-click menu
- User asked for it back in the portrait menu even though Character > Class also has it. ProfCap.lua `MENU_UNIT_SELF` now starts with it (label uses `UnitClass("player")`, calls `GuideToClassTrainer`). Hunter ammo vendor stays Character-tab only. Option tooltip updated. Not tested in game.

## v0.31.91 (2026-11-30) - pet bar blocked in combat: SlotReady no longer hooks the shared Cooldown methods. NOT tested in game.
User screenshot: "the game blocked PetActionButton10:SetShown() / PetActionBarButtonContainer10:SetShown() (ADDON_ACTION_BLOCKED)".
- Saved stack (blockedLog, 08:14:41, in combat): BONUSACTIONBUTTON1 keybind -> PetActionButtonDown -> CastPetAction -> PET_BAR_UPDATE fired synchronously -> PetActionBarMixin:OnEvent -> Update() -> UpdateShownButtons (Blizzard_ActionBar/Shared/ActionBar.lua:210/213) -> all 10 buttons + containers SetShown blocked, blamed on P13Tweaks. CastPetAction itself was NOT blocked, so the taint entered inside Update(), whose only addon-touched step is UpdateCooldowns -> CooldownFrame_Set -> cooldown:SetCooldown/Clear.
- Suspected cause: SlotReady did `hooksecurefunc(getmetatable(cooldown).__index, "SetCooldown"/"Clear"/...)` on the Cooldown method table every cooldown in the game shares, installed at login even with no squares marked (Dvalin has no pet squares marked). Replaced it with per-square HookScript OnShow (start) / OnHide (end, ignored if IsShown() is still true = the bar was hidden) / OnCooldownDone, only on marked squares.
- Blizzard sources read via `python tools/casc_named.py <outdir> "Interface/AddOns/Blizzard_ActionBar/Shared/PetActionBar.lua" ".../ActionBar.lua"` (writes flat names like Interface_AddOns_..._PetActionBar.lua).
- To verify in game: pet abilities in combat give no blocked message; Dvalin's ActionButton6 / MultiBarBottomLeftButton6 still ding (/p13 squares debug saves the log).

## v0.31.90 (2026-11-30) - dungeon maps: investigation + position diagnostic. Nothing drawn yet.
User asked for dungeon maps from the minimap pictures (like Undercity).
- **Forever has NO uiMaps for dungeons.** The client's UiMap.db2 has 60 rows (947, 1411-1464 zones/cities/BGs, 2482, 2521, 2524, 2548, 2652, 2665) and UiMapAssignment.db2 61 rows; none for any dungeon; not in DBCache.bin either. So the old `mapTerrainDungeons` path (dungeon uiMaps of type Dungeon) can never trigger here - probably never worked. A dungeon map must be our own drawing by world position.
- Reading db2s: these tables are locale-split in root (several entries per FDID, only content flag 0x202 is local); `gen_terrain_data.root_ckeys` takes the FIRST entry, which may not be the local one. Scratch fix took the first LOCAL entry.
- The pictures work the same as Undercity (WMOMinimapTexture.db2, 2 px/yd, anchored to MOGI boxes); checked on Wailing Caverns (Forever WMO 7952328, id 21066, global WMO in the WDT MODF, yaw 0), Deadmines (ADT obj0 MODFs, WMO 108483 id 500 + 108538), BRD (WMO 8446058 id 21773, 123 pictures). Problem: stacked floors (BRD is a mess drawn all at once), so a floor split is needed; and WC's stitched picture didn't look clean yet (unexplained).
- New TEMPORARY diagnostic (MapTerrain.lua): inside any instance, every 5 s when it changes, `P13TweaksDB.dungeonPosLog` gets UnitPosition (secret/nil?), instance, best map, shown map, indoors. Decides whether a dungeon map can show where you are.

## v0.31.89 (2026-11-30) - Undercity map drawn from the city's own minimap pictures. NOT tested in game.
User: "Undercity still only has the painted map". Done = option 2 of the v0.31.18 open idea.
- **Which WMO**: the Undercity placed in the world (Tirisfal obj0, map tile col 31 row 28, MODF flag 0x8) is Forever's newer copy `world/wmo/autogen-names/undercity/20736.wmo` (FDID 7675285, MOHD WMO id 20736), NOT the classic `lorderon/undercity/undercity.wmo` (114612, WMO id 1150). Same 216 groups (only 94 and 207 differ). Placement: pos (16826.8, 62.5, 15418.9) -> world X 1647.8, Y 239.9; yaw 179.5.
- **Pictures**: `WMOMinimapTexture.db2` (FDID 1323241, WDC5): fields group, block x, block y (+256 offset), picture FDID; WMO id is in the relationship data. 217 pictures for WMO 20736, all in the client. A picture is 2 px/yard, blocks of 256 px = 128 yards; picture column 0 / bottom row = the group box's low x / low y corner, columns run +x (north), up = +y (west). Found by matching picture sizes and content edges to the MOGI boxes; the stitched result (scratch only) is a clean Undercity, and Sylvanas's throne room comes out at about her known spawn spot.
- `tools/gen_terrain_data.py`: `CITIES`, `wmo_minimap_rows` (minimal WDC5 reader for this table only; asserts if the layout changes), `city_pieces` -> `ns.TerrainCities[1458] = { {fdid, centreX, centreY, eastWestYards, northSouthYards, sublevel}, ... }` appended to `MapTerrainData.lua`. Sublevel -8..7 = rank of the group's top z (lower floors drawn first). The 0.5 deg left over from yaw 180 is applied to each picture's centre only (pictures aren't turned); **the sign of that 0.5 deg is my derivation, unconfirmed** (at most ~3.5 yards off at the city's edge).
- `MapTerrain.lua`: `Bounds()` no longer refuses 1458 when city data exists; `Segments()` marks the segment `city`; new `DrawCity` draws every picture (key = -FDID) with `SetTexCoord(1,0, 0,0, 1,1, 0,1)` (quarter turn) and `SetDrawLayer("BORDER", sub)`; terrain tiles now reset their draw layer to 0 (pooled textures). The Terrain/Painted button now shows on the Undercity map.
- v0.31.87-88 (same day): blocked `Frame:SetPropagateMouseClicks()` from the game's map pins (stack `SharedMapPoiTemplates` <- `MapMemory.lua:67` SetMapID) is now silenced like SetPassThroughButtons (Core.lua, only when the stack has `Blizzard_MapCanvas`); `MapMemory.Restore` no longer calls `SetMapID` in combat (zoom/pan still restored).
- Unconfirmed in game: that `GetWorldPosFromMapPos(1458)` gives world 0 positions (if not, Undercity just stays painted, as before); alignment with the player arrow; stacked floors look like the minimap's.

## v0.31.84-86 (2026-11-29) - nearest herb bag seller, command only. NOT tested in game.
- Asked for "right-click portrait -> closest bag seller". 0.31.84 added "Mark closest Bag Vendor" (plain bags, container subclass 0); 0.31.85 changed it to herb bags, biggest only; 0.31.86 **removed it from the portrait menu on request**. What remains: `/p13 herbbag` (Character.lua `MarkHerbBagSeller`, exported as `ns.MarkHerbBagSeller`).
- How: one paced scan of `LibQuestieDB.Item.GetAllIds()` (1000/frame) for class 1 / subClass 2 items with a `vendors` list; keeps the most slots (parsed "(%d+) Slot" from `C_TooltipInfo.GetItemByID`, item level if unknown), then reuses `MarkVendor` (nearest friendly seller + map waypoint). Prints a reputation reminder. No vendor-sold herb bag -> says tailors make them and marks the nearest Auction House (`ns.GuideToNpc("AUCTION")`).
- Unknown: whether any vendor sells herb bags on Forever (classic ones were tailor-made). QuestieDB data is baked CBOR in TOC metadata, not readable offline from the Lua files.

## v0.31.75-83 (2026-11-28) - Character > Class trainer list fixed and redone as trainer-window rows; hunter pet trainer Mark. NOT tested in game.
- **Trainer list never filled (bug)**: Forever's trainer API is the modern one (verified from the client's `Blizzard_TrainerUI/Mainline/Blizzard_TrainerUI.lua` via casc_named.py): `GetTrainerServiceInfo(i)` = name, **type**, icon, reqLevel, rank(subText), category; `SetTrainerServiceTypeFilter(type, bool)` takes **booleans** (we passed 1/0 -> error inside pcall -> `recordingTrainer` stuck true, nothing ever saved; user's WTF had no `charSupplies[..].trainer`). `RecordTrainer` now detects the signature (2nd return is a type string), sets filters with bool (falls back to 1/0), wraps the read in pcall and always resets the flag. Class-trainer detection itself was fine (`charProgressTrainer` had Dvalin = 8).
- Each recorded spell now also saves `icon` and, for not-yet-learned spells, `tip` = the trainer's tooltip lines (`TrainerTooltip`: `C_TooltipInfo.GetTrainerService` if present, else a hidden `P13TweaksTrainerScanTip` GameTooltip; also `spellID` from data.id). **Needs a new trainer visit** to get icons/tooltips.
- Display: `SpellRow`/`SpellHead`/`PlaceSpells` in Character.lua draw each spell like the trainer's `ClassTrainerSkillButtonTemplate`: 36px icon, GameFontNormal name (gold; red + desaturated icon if too low), rank below (SystemFont_Shadow_Small), cost right (or red "Requires level N"); hover = saved tooltip (fallback SetSpellByID / name). Rows hang off the Trainer row via `row.spells`. No count/total-cost summary (user: not needed), no cap on number of rows. Class header no longer shows "N to train" (the "trainer" due hint still shows when no list is saved yet).
- Hunter: "Pet trainer" row with Mark -> `ns.GuideToNpc("PET")`; ProfCap.lua BuildTrainers adds key `PET` for QuestieDB NPCs titled "pet trainer" (not "battle pet"). Title on Forever unconfirmed.
- Foliage test slider (Environment Detail + Ground Clutter, CVars `graphicsEnvironmentDetail`/`graphicsGroundClutter` 0-9 per client Graphics.lua) was added and then **removed on request** (user didn't like it). Core.lua ADDON_LOADED restores any saved `foliageSaved` CVars once and clears `foliageSaved`/`foliageTest`. Still offered, not built: camera `cameraIndirectVisibility`, and `SoftTargetInteract` + Interact key for mining through leaves.
- Version.lua had been left at 0.31.74 during 0.31.75-81; now in sync (0.31.83).

## v0.31.42-74 (2026-11-28) - new "Character" tab (will replace Character Progression). Mostly NOT tested in game.
User fixed two in-game errors during the session (GetItemQualityColor missing on Forever; TRADE_SKILL_UPDATE unknown event), so the tab loads and Gear rendered; everything else is untested.
- New `Features/Character.lua` (both .tocs, after LevelLog.lua; **new file = full game restart**). Options.lua LAYOUT: first tab `Character`, `page = "character"`, icon `Interface\Icons\ClassIcon_<CLASSTOKEN>` (verified in the client with casc_named.py). `/p13 char` opens it. Options window height is now fixed at 75% of UIParent height (Options.lua FitHeight; tabs scroll).
- Page = sections with a shared foldable header (`MakeHeader(label, foldKey, id)`: "- Name" left, one-line summary right; fold state `Picks()[foldKey]`). Order user-editable: "Edit order" toolbar button at top right toggles up/down arrows on headers (arrows always enabled; moving past the ends is a no-op); order saved in `Picks().order`, ids in `DEFAULT_ORDER` = class, food, gear, profs (new ids are appended automatically). `Picks()` = `P13TweaksDB.charSupplies["Name-Realm"]` (per character).
- **Food & drink**: picker for food type (bread/meat/cheese/fruit/mushrooms/fish; item IDs + fallback levels in FOOD); rows `Lv N | food xCount / drink xCount` paired by tier index with the water/juice line (DRINK). Names/icons/levels from GetItemInfo. Clicking a food or drink = waypoint to its nearest friendly vendor (QuestieDB `Item.Get(id,"vendors")` -> NPC spawns; `MarkVendor`/`MarkAt` use C_Map.SetUserWaypoint + supertrack). "Mark any" = nearest vendor of any food at your tier. Conjured food/drink and the separate drink picker were removed on request.
- **Gear**: two columns like the character sheet + weapons (MH/OH, Ranged/Ammo). Quality colour via own `QualityColor` (Forever has no global GetItemQualityColor). Ammo slot gives no link on Forever -> `SlotLink` falls back to GetInventoryItemID. Header: avg ilvl (no shirt/tabard/ammo) + empty count.
  - "Search for upgrades": indexes QuestieDB items once per session (400/frame) to vendor-sold armor/weapons; candidates = req level <= yours, friendly vendor spawning in your current zone (`ZoneOf` walks map parents to zone type); scored with `ns.GearScore` (new export in CharProgress.lua = same scoring as the upgrade tooltips) vs equipped; red tooltip lines (C_TooltipInfo) = unusable. Green slot + "+N%" + price; click = waypoint to that vendor. Cleared on equipment/zone/level change.
  - Prices: exact from merchant windows (`P13TweaksDB.vendorPrices[itemID]`, recorded on MERCHANT_SHOW/UPDATE), else "~" estimate = 4x GetItemInfo sell price. Tried reading ItemSparse.db2 (fdid 1572924) / Item.db2 (841626) from CASC: the local copies are **encrypted** (BLTE 'E' chunks) -> not usable.
- **Professions** (`ns.ProfessionList`, `ns.GuideToProfTrainer` exported from ProfCap.lua): rank, skill bar, Trainer button, next-rank requirements (book/quest notes for Fishing/Cooking/First Aid), gathering zone tips, skinning max level, First Aid bandages, recipe counts recorded from the profession window (C_TradeSkillUI first, old API fallback; events registered with pcall). Tips are classic knowledge, flagged in the UI as unconfirmed for Forever.
- **Class** (`ns.ClassSummary` exported from CharProgress.lua): Plan (+ Change), Talents (unspent, next step in plan, Talents button), Best stats, Trainer, hunter Ammo + Pet, class reagents with Mark buttons (REAGENTS table, classic levels, flagged unconfirmed).
  - Change = pick list of the class's built-in plans + custom plan. Custom plan (name, main tree, up to 6 stats in order) saved in `Per("charProgressCustom")`; pick `"custom"` in `charProgressBuild`. CharProgress `CustomBuild()` makes weights = stat scale (CUSTOM_STATS, e.g. crit 7, agi 2) x rank factor; custom weights always win over RestedXP (`Weights`), and TreeGroups doesn't switch trees for custom. Editor window opens centred and closes the P13 window; Delete (editor button + list entry) via StaticPopup `P13TWEAKS_DELETE_PLAN`.
  - Trainer: records the class trainer's whole service list on TRAINER_SHOW (filters temporarily set to show all, then restored; echo TRAINER_UPDATEs ignored for 0.5 s, real ones re-read 0.3 s later) into `Picks().trainer`; shows what's learnable now + total cost, and the next level's spells. Needs one visit per character; refreshes every visit. User tabled reading class spell tables from client files.
- ProfCap.lua portrait menu: removed "Mark closest Class Trainer" and hunter "Ammo vendor" (now in Character > Class); kept the Profession Trainer submenu (user: useful for helping others / learning new ones). "Vendor (to sell)" now skips mount sellers by title (`IsMountSeller`: breeder, mount, riding, raptor handler, mechanostrider, kodo, ...).
- CharProgress tab: removed "Good to know" and "Different in WoW Forever" sections (data D.general / cls.forever left in CharProgressData.lua, unused).
- Core.lua: ADDON_ACTION_BLOCKED/FORBIDDEN from ANY addon now saved to `P13TweaksDB.blockedAny` (last 20: addon, func, combat, stack) - user sees "Interface action failed because of an AddOn" without a name. Existing `blockedLog` only had the known harmless SetPassThroughButtons (map toggled in combat). Next: read blockedAny from the WTF file after the user reproduces it.

## v0.31.41 (2026-11-28) - "the game blocked Button:SetPassThroughButtons()" chat spam silenced (user screenshot). NOT tested in game.
- `blockedLog` stack: TOGGLEWORLDMAP (closing the map in combat) -> ClearFocusedQuestID -> QuestDataProvider:RefreshAllData -> AcquirePin -> MapCanvasPinMixin:CheckMouseButtonPassthrough -> SetPassThroughButtons (protected in combat). Blizzard code, blamed on us via taint: RefreshAllData reads `GetMap():GetMapID()`, and our features write it with `WorldMapFrame:SetMapID` (MapMemory on every open, MapSeamless, MapCenterKey, MapDungeonQuests). Already happening on 0.31.39.
- Harmless (blocked, not forbidden: the call is skipped, only right-click passthrough on pins acquired in combat is lost). Core.lua's ADDON_ACTION_BLOCKED handler still logs it to `blockedLog` but no longer prints when func is SetPassThroughButtons and the stack has Blizzard_MapCanvas. Root fix would mean not calling SetMapID - rejected, it would break those features.

## v0.31.40 (2026-11-28) - sound when you leave combat. NOT tested in game.
- New `Features/CombatEnd.lua` (both .tocs, after SlotReady.lua; **new file = full game restart**). Option `combatEndSound` (toggleNumber, default on; `combatEndMin` seconds, default 3), Combat > new "Fights" section in Options.lua.
- PLAYER_REGEN_DISABLED records fight start; REGEN_ENABLED plays SOUNDKIT.IG_PLAYER_INVITE (880) if fight >= min seconds and not dead. If the pet is still in combat, polls every 0.25 s (max 15 s); re-entering combat while waiting continues the same fight.
- Also this session: user asked whether marked squares can tell ranged vs melee (yes in principle: GetActionInfo -> spell range; unverified on Forever) and in-combat detection; then decided against the extra complexity. Nothing built for that.

## v0.31.39 (2026-11-28) - first Done in square picking did nothing (user report). Dinging TESTED IN GAME: works.
- `slotReadyLog` in the user's WTF showed MultiBarBottomLeftButton6 "done after 6.00 s -> DING" x4 (Arcane Shot), so the cooldown-animation approach works on Forever, in and out of combat as far as seen.
- Bug: `MakeBanner` set OnHide, then called `f:Hide()` on the freshly shown frame -> StopPicking ran during the first StartPicking (picking already true), so the real Done found `picking == false` and left the overlays up. Fix: Hide before SetScript("OnHide"); Done calls StopPicking directly; StopPicking always hides overlays.

## v0.31.38 (2026-11-28) - marked-square dot moved to the top-left corner (user request).

## v0.31.37 (2026-11-28) - marked action bar squares ding when ready. NOT tested in game.
User asked to pick specific action bar squares that play a sound when whatever is on them goes from not ready to ready.
- New `Features/SlotReady.lua` (both .tocs, after SpellReady.lua; **new file = full game restart, not just /reload**). Options `slotReady` (toggleButton "Pick", default on) and `slotReadyMarks` (green Blob.tga dot top-right of marked squares, default on), Combat > Spells. `/p13 squares` = pick mode, `/p13 squares clear`, `/p13 squares debug` (saves `P13TweaksDB.slotReadyDebug`: found buttons, marked + state, hooked, last 40 log lines from `P13TweaksDB.slotReadyLog`).
- Squares saved per character: `P13TweaksDB.slotReadySquares["Name-Realm"][buttonName] = true`. Buttons: ActionButton, MultiBarBottomLeft/BottomRight/Right/Left, MultiBar5-7 (1-12), PetActionButton1-10. No bar addon installed on the user's PC.
- **Forever uses the Mainline (retail) action bars.** Read from the client with the new name-hash CASC reader (`tools/casc_named.py <outdir> <path>...`, Jenkins hashlittle2 of the upper-case backslash path; reuses gen_terrain_data.py's CASC reader. Use it to read any Blizzard interface file on Forever): `Blizzard_ActionBar\Shared\ActionButton.lua` `ActionButton_ApplyCooldown` calls `cooldown:SetCooldown()` while `isActive`, else `cooldown:Clear()`; pet bar uses `CooldownFrame_Set`.
- Detection needs no cooldown numbers (they're secret in combat): hooks on the shared Cooldown metatable (`SetCooldown*` = start, `Clear` = end) + `OnCooldownDone` HookScript on marked squares. Own-clock run length > 1.75 s = real cooldown -> ding (GCD runs are 1.5 s). The square's identity (`action:GetActionTexture`, pet `GetPetActionInfo` texture) must match at start and end, so swapping spells / bar paging doesn't ding. Sound = SpellReady's auction bell, max one per 0.25 s.
- Pick mode: insecure overlay Buttons (strata DIALOG) SetAllPoints on each visible square + banner with Done (Esc works); refused in combat and ends when combat starts. Marks are child frames of the bar buttons, so they're made/changed out of combat only (deferred to PLAYER_REGEN_ENABLED).
- Unconfirmed: that the hooks see Blizzard's calls on Forever and that OnCooldownDone fires with secret values. If nothing dings, have the user run `/p13 squares debug`, /reload, and read the WTF file.

## v0.31.31-36 (2026-11-28) - quest items marked in bags (works in Bagnon). TESTED IN GAME: works.
User asked for a small, unobtrusive icon on quest items in the bags, toggleable in /p13.
- New `Features/BagQuestIcon.lua` (both .tocs, after BagMiddleSort.lua). Option `bagQuestIcon` (default on), Towns tab -> Bags section. Draws a 14 px `Interface\GossipFrame\AvailableQuestIcon` ("!") at the slot's TOPLEFT (-2, 2), OVERLAY sublevel 7.
- Quest test: `C_Container.GetContainerItemQuestInfo` (isQuestItem / questID), else item class 12 (`Enum.ItemClass.Questitem`) via GetItemInfoInstant (catches quest drops the game doesn't flag).
- **The user uses Bagnon.** Its addon table is `_G.Bagnon` on Forever (NOT `_G.BagBrother`, even though the code lives in the BagBrother folder; frames are named `BagnonContainerItemN`). Hooked with `hooksecurefunc(Bagnon.Item, "UpdateBorder", ...)` - Poncho classes look methods up through the `__index` chain, so ContainerItem buttons get the hook. Uses the button's own `GetQuestInfo()` plus the class check. Tries `Bagnon`, `BagBrother`, `Combuctor`, `Bagnonium` on every ADDON_LOADED until hooked.
- Default bags: walks ContainerFrame1-13 / ContainerFrameCombinedBags / BackpackFrame children (depth 4) + `EnumerateValidItems`. **On Forever, `EnumerateValidItems` yields the button as the FIRST value** (the `for _, b in` form gives nil). `BagMiddleSort.lua` HookFrame has the same bug (its slot hook gets nil; it still works via the GLOBAL_MOUSE_UP fallback) - not fixed yet.
- `/p13 bagquest`: diagnostics (hover a slot first), also saved to `P13TweaksDB.bagQuestDebug`; user /reloads and Claude reads WTF\...\SavedVariables\P13Tweaks.lua. The user can't copy chat, so every future diagnostic must save this way.
- Version.lua had fallen behind (0.31.26 while the .tocs said 0.31.30); all three files are now 0.31.36.

## v0.31.27-30 (2026-11-27) - farming tracker window trimmed, expands upwards, header click toggles
User requests, one per version. Not tested in game.
- v0.31.27: removed the window's hover tooltip (item list with V/A prices) and `TOOLTIP_MAX`; help text no longer says "Hover the window". The -/+, Finish and mob-line tooltips stay.
- v0.31.28: removed the **Expeditions** button (user saw no point). `/p13 farm log` and the Farming tab still exist.
- v0.31.29: window is now anchored/saved by **BOTTOMLEFT** (`farmSessionPos = { "BOTTOMLEFT", "BOTTOMLEFT", left, bottom }`), so expanding and the growing mob list push the title bar up. Older TOPLEFT/CENTER saves are converted one frame after the first layout (no visible jump). Replaces the v0.31.26 TOPLEFT note below.
- v0.31.30: a plain left-click on the title bar (top 24 px, cursor y vs `GetTop()` / effective scale) toggles `farmSessionCollapsed`; `self.dragged` (set in OnDragStart, cleared OnMouseDown) stops a drag from toggling.

## v0.31.26 (2026-11-27) - farming tracker window collapses
User asked for the tracker window to be collapsible. Not tested in game.
- `FarmSession.lua`: -/+ button (UI-MinusButton / UI-PlusButton textures) in the title bar left of the X; `P13TweaksDB.farmSessionCollapsed`. Everything but the status line now lives in a `body` frame that's hidden when collapsed; collapsed = 52 px tall, status line also shows gold/hour (auction, else vendor).
- Window is now anchored/saved by TOPLEFT (drag stop saves `{ "TOPLEFT", "BOTTOMLEFT", left, top }`; an older CENTER position is converted after the first layout), so collapsing keeps the title bar in place.

## v0.31.25 (2026-11-27) - Farming tab: a record of farming expeditions
User: move farming out of Combat into its own tab; record each farming "expedition" and list them, to show where it's worth going back to farm gold. Not tested in game.
- `Options.lua` LAYOUT: new tab "Farming" (3rd, icon INV_Misc_Coin_02, page `farmLog`), section "Farming tracker" = farmSession, farmHeatMap, farmHeatMinimap (removed from Combat).
- `FarmSession.lua`: window's Reset -> **Finish** (saves, no Shift needed) + **Expeditions** button (opens the tab). `Finish()` appends to `P13TweaksDB.farmHistory` `{ id (P13TweaksDB.farmNextId), started, ended, elapsed, kills, items, coin, vendor, ah, noAH, priceSource, zone (most kills), zones, mobs = ranking (npc,name,kills,vendor,ah,perKill), spots[npc], loot (top 10 by value) }` - prices frozen at Finish - then clears the run (stopped). Empty runs aren't saved. `/p13 farm reset` still discards; new `/p13 farm finish`, `/p13 farm log`. Per-kill zone from `GetZoneText()` into `d.zones`. `d.started` set on first Start.
- Heat selection is now `P13TweaksDB.farmHeatSel = { exp = id|nil(current run), npc = npc|nil(all mobs) }` via `ns.FarmHeatIs/ns.FarmHeatToggle` (FarmSession); old `farmHeatNpc` cleared in Core. Finishing while the current run's heatmap is shown re-points it to the saved expedition. `FarmHeat.lua` `Spots()` returns a list of spot lists.
- New `Features/FarmLog.lua` (both .tocs, after FarmHeat.lua): page "Best zones" (sum ah / sum time per main zone, all expeditions) and "Expeditions" (run in progress first, then sorted by auction gold/hour or newest - `P13TweaksDB.farmLogSort`); each: zone/date, Map (all its kills as heatmap) / Shift-click Delete, time, kills, auction/hr (total), vendor/hr, best 3 mobs per kill, other zones. Refreshes every 3 s while a run is recording. `loot` is saved but not shown yet.
- Possible later: a note/name per expedition, showing the saved loot list, opening the map to the zone (avoided: taint risk).

## v0.31.24 (2026-11-27) - fix "P13Tweaks has been blocked from an action only available to the Blizzard UI"
User got that popup after v0.31.23. No taint.log / BugGrabber on the PC, so the function name is unconfirmed, but the only new thing that can trigger it was `FarmSession.lua` registering **`COMBAT_LOG_EVENT_UNFILTERED`** (for mob names) - the first CLEU use in the addon; this client has Midnight-style secret values, where addons may not register CLEU. **Lesson: never register COMBAT_LOG_EVENT_UNFILTERED.**
- Removed CLEU. Mob names now come from `PLAYER_TARGET_CHANGED` / `UPDATE_MOUSEOVER_UNIT` (while recording) plus target/mouseover at loot time; secret GUIDs/names are skipped (also a secret loot-source GUID in `MobSource`).
- `Core.lua`: catches `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` for P13Tweaks: prints the function and keeps the last 10 in `P13TweaksDB.blockedLog` (time, event, func, version, debugstack). Read it from `_forever_\WTF\Account\<acct>\SavedVariables\P13Tweaks.lua` if it happens again.

## v0.31.23 (2026-11-27) - Kill heatmap for a farmed mob (world map + minimap)
User asked to record where each kill happens and click a mob in the list to see a heatmap on the map and minimap. Not tested in game.
- `FarmSession.lua` `CountMob`: on a new kill, saves `UnitPosition("player")` (you're in loot range of the corpse) as `{ instanceID, X, Y }` (whole yards) in `mobTypes[npc].spots`, max 1000 per mob (oldest dropped). Kills from before this version have no spots. The 5 "Best mobs" lines are now Buttons: click = `P13TweaksDB.farmHeatNpc` = that npc (click again = off; highlighted green when shown). `/p13 farm heat off` clears it.
- New `Features/FarmHeat.lua` (both .tocs, after FarmSession.lua): kills grouped into 30-yd cells (avg position), each drawn as `Media/Blob.tga` (new, from `tools/make_blob.py`: white soft spot, tinted by SetVertexColor) 80 yd across, yellow->red and more opaque by kill count / max. World map: layer in `sc.Child` (zooms with the map), frame level +18, `C_Map.GetMapPosFromWorldPos(inst, vec, mapID)` cached per bin per map, min 12 screen px; redraw by SigSame + `ns.AddMapLayerRefresh`. Minimap: projected like MapDrawMinimap (reuses newly exported `ns.MINIMAP_YARDS` / `ns.minimapIndoors`), spots near the round edge shrink to stay inside. Options `farmHeatMap`, `farmHeatMinimap` (default on), in Combat > Farming.
- Not drawn on the separate tilesheet map window (MapSheet.lua); add there if asked.

## v0.31.22 (2026-11-27) - Farming tracker lists the most profitable mobs
User asked for the most profitable mobs to be listed. Not tested in game.
- `FarmSession.lua`: `farmSessionData.mobTypes[npcID] = { name, kills, coin, items[itemID]=count }` (npcID = 6th part of the Creature GUID). Kill counted once per GUID at loot snapshot; items credited to their slot's source GUID; coin credited to the first mob in the loot window (`coinMob`) - rough with AoE loot.
- Names: target/mouseover GUID match while looting, else a GUID->name cache from CLEU `UNIT_DIED`/`PARTY_KILL` (only while running, capped 500); fallback "NPC <id>". A missing name fills in on the next loot from that mob type.
- Window (now 360 wide, height grows): "Best mobs" = top 5 by average value per kill (auction value with vendor fallback if TSM/Auctionator, else vendor), with kill count and total. `/p13 farm mobs` prints the full ranking. Few kills = noisy average (one lucky green tops the list); kill count is shown so that's visible.

## v0.31.21 (2026-11-27) - Farming tracker (vendor vs auction estimate)
User asked for a start/stop recorder of every item looted from mobs, with a rough estimate of what farming it is worth sold to a vendor vs at the AH's average sale price. Not tested in game (no Lua on this PC).
- New `Features/FarmSession.lua` (in both .tocs after FishSession.lua). Option `farmSession` (toggleButton, default off) = window shown; in LAYOUT Combat > "Farming". Window: Start/Stop(/Resume), Shift-click Reset, hover = item list sorted by auction value. `/p13 farm [start|stop|reset|show|hide|debug]`.
- Saved in `P13TweaksDB.farmSessionData` (running, elapsed, items[itemID]={link,count}, coin, mobs) - survives /reload. Elapsed is ticked +1 s by a C_Timer ticker only while running and logged in, so time logged out doesn't count.
- Loot counts only when `GetLootSourceInfo(slot)` GUID is `Creature-`/`Vehicle-` (skinning counts; fishing, herbs/ore, chests, bag items don't). Items counted at `LOOT_SLOT_CLEARED` from a LOOT_READY/LOOT_OPENED snapshot (same approach as FishSession). Coin = positive `PLAYER_MONEY` deltas while a mob's loot window is open (+0.5 s after close for auto-loot).
- Vendor = sell price (GetItemInfo #11) x count + coin. Auction = TSM `DBRegionSaleAvg`, else Auctionator `GetAuctionPriceByItemLink`; items with no AH price fall back to vendor price (marked `*`); + coin. Per hour shown after 60 s.

## v0.31.19-20 (2026-11-26) - Progression tab: when each level was reached
User asked to track level-ups across their characters, in a new "Progression" tab, each level listed as epoch and as local time. Not tested in game (no Lua on this PC).
- New `Features/LevelLog.lua` (in both .tocs after CharProgress.lua). Account-wide `P13TweaksDB.levelLogData["Name-Realm"] = { class, levels = { [lvl] = { t = time(), seen = true|nil } } }`. `PLAYER_LEVEL_UP` (arg1 = new level) saves the exact time; `PLAYER_LOGIN` saves the current level with `seen = true` ("first seen": the real time is unknown), shown in grey. The first time recorded for a level is never overwritten.
- Page `ns.customPages.levelLog`: current character first (class colour), then the others A-Z; columns Level / Epoch / Local time (`date("%Y-%m-%d %H:%M:%S", t)` = the PC's local time). Option `levelLog` (toggle, default on) in LAYOUT tab "Progression" > "Level log" (sidebar slot 2, under Character Progression). Command `/p13 levels` opens the tab.
- v0.31.20 fix: the data was first saved under `levelLog`, the same key as the option (boolean) -> "attempt to index local 'log' (a boolean value)". Data moved to `levelLogData`; `Log()` resets it if it isn't a table. **Lesson: option keys and data keys share P13TweaksDB; never reuse a key.**
- Possible later additions (not asked): /played time per level (`TIME_PLAYED_MSG`), removing a deleted character from the list.

## v0.31.18 (2026-11-26) - Undercity keeps the game's city map
User: in Undercity the custom (terrain) map shows no city. Cause: terrain tiles are a top-down view, so on Undercity's map (uiMap 1458, id confirmed from Questie's QuestieMapUtils.lua) they showed only the surface ruins and hid the painted city. Not tested in game.
- `MapTerrain.lua` `Bounds()`: new `UNDERGROUND_CITY = { [1458] = true }` -> no terrain there, painted map shown, Terrain/Painted button hidden. Ironforge (1455) probably has the same problem; add it if the user reports it.
- `Version.lua` was still 0.31.16; now synced with the .tocs at 0.31.18.
- **Open idea (user asked, no answer yet)**: use the minimap's own textures for the city. Option 1 = existing Cave view (should already be offered in Undercity since it's indoors and uiMap type Zone; unconfirmed). Option 2 = full pannable city map from the client's WMO minimap tiles: `WMOMinimapTexture.db2` (GroupNum, BlockX/Y, FileDataID, WMOID) + Undercity WMO root (MOGI group bounds) + its placement (MODF in the Tirisfal ADT obj files), read with `tools/gen_terrain_data.py`'s CASC reader. Hard part: stacked levels (canals / upper ring / inner city overlap).

## v0.31.17 (2026-11-25) - map drawings packed into fewer messages
User asked to compress line data so it reaches the group faster. Not tested in game (no Lua on this PC); the encoder/decoder was checked with a line-for-line Python port (800 random lines round-trip exactly).
- New `L` record replaces `S` + `T`: thickness is inside the line record (the separate `T` message was sent for nearly every line). Points after the first of each piece are steps: 2 chars (step <= 22 of 4095), 3 chars (<= 177), or `/` + 4-char full position. Same 12-bit precision. Pieces fill up to ~216 chars instead of a fixed 50 points: a typical line is 2-3 chars/point (was 4), so a long line takes ~3 messages instead of 6+1.
- `Send` now queues and sends on the next frame; `Pump` packs queued records into one message, separated by `~` (resend to a newcomer, erase withdraw+pieces, several short lines).
- Old `S`/`T` messages are still understood. **Older versions do not understand `L`**: both players need 0.31.17 to see each other's new lines.

## v0.31.16 (2026-11-25) - map drawings reach the group faster
User: partner sees the drawing play out slowly after it's finished, "as if I'm actively drawing". Not tested in game (no Lua on this PC).
- Cause: `MapDraw.lua` send queue was BURST 4 / one msg per 1.5 s, on the wrong idea that quest sharing shares the limit (it has its own prefix, P13Q vs P13M). A line is 1-6 `S` msgs + a `T` (thickness) msg; the default brush (4) != THICKNESS (3), so nearly every line pays the `T`. A few lines queued for 10-20 s.
- Now BURST 10 / REFILL 1.0 (usual per-prefix game limit; **not confirmed for Forever**), ticker 0.25 s. `Pump` checks the send result (`Enum.SendAddonMessageResult` throttle codes, or `false` on old clients): a refused message goes back to the front of the queue (up to 10 retries in a row) so lines never drop or reorder.
- Next step if still slow: fold thickness into the `S` message to save one msg per line (protocol change; both players must update).
- Also answered: items "searched" at login are the RangeBeep `RANGE_ITEMS` (RequestLoadItemDataByID so IsItemInRange works); harmless.

## v0.31.15 (2026-11-25) - gear scoring for every talent tree
User: "for gear recommendations account for each of the talent trees instead of just one". Not tested in game (no Lua on this PC).
- `CharProgress.lua`: `TreeGroups(cls, talents, build)` gives weights for each of the class's 3 trees; trees with identical weights (by `WeightsSig`) share a group, e.g. "Arms/Fury". Main group first = `talents.top` (most points), else the plan's tree. **Change:** main weights now follow your top tree even if the chosen plan is another tree (Holy paladin with a Ret plan gets healer weights).
- Per-tree source (`WeightsForTree`): RestedXP set whose Spec names the tree (`RXPWeights(..., strict)`: never another tree's set; no-Spec sets like Mage/Warlock count for all trees) > that tree's build plan weights > `TREE_FALLBACK` (Holy Pal, Holy/Disc Priest, Resto Shaman/Druid: **P13's own rough healer numbers, unconfirmed**) > main tree's weights.
- `OwnWeights` now also accepts full `ITEM_MOD_*` keys (healers: damage-only spell power 0.1).
- Tooltip: one line per group ("P13 Arms/Fury (yours): upgrade +12% ...", "P13 Protection: worse -20% ..."); single group = old single line. Shift breakdown = main group only. Verdict logic split into `TreeVerdict` (returns text, kind; "pending" / "skip").
- Page "Gear: what to look for": "Best stats for <trees>" per group with source. Bag upgrades, chat upgrade notices and stat tags use the main tree only (`TipWeights()`).

## v0.31.14 (2026-11-25) - Forever dungeons in the Dungeon quest picker
- `MapDungeonQuests.lua` DUNGEONS: added Ruins of Lordaeron (16611 + 16612/16614/16615/16617), The Hall of Thanes (16919), Excavation Site (16732 + 16877-16880), City of Dalaran (16544, 16558, 16559). Area ids from QuestieDB `support/Forever/Zones/dungeons.lua` + `subZoneToParentZone.lua`. If one shows 0 quests, check QuestieDB has quests there. (Version.lua was left at 0.31.13 for this one; synced in 0.31.15.)

## v0.31.13 (2026-11-25) - pickup places for item-started dungeon quests
User: button said 6 to pick up, Shift-click said none. Guess (not confirmed): those quests have no giver spawn points (item-started, or giver area missing from the area map); `counts.total` counts them anyway. Not tested in game.
- New `StartPoints(stepId)` in `MapDungeonQuests.lua` (cached): `ns.QuestGiverPoints`, else for `startedBy[3]` items the spawns of the item's `npcDrops` / `objectDrops` (name "X (drops Item)", max 12). Used by both the pins (`PointsOn`) and the Shift-click cycle.
- If still nothing to show, the chat line names the quests QuestieDB can't place. Ask the user for that line if it shows up.

## v0.31.12 (2026-11-25) - Shift-click the Dungeon map button to go to each pickup place
Not tested in game.
- `MapDungeonQuests.lua`: Shift-left-click the Dungeon button = next pickup place, Shift-right-click = previous. `PickupStops(d)` = one stop per giver spot (uiMap + whole-number x/y) over `Entries(d)` + `ns.QuestGiverPoints`; ordered takeable first, then your current zone, then zone name, then y/x. `ShowOnMap` cancels the tile-map zoom, `SetMapID` (ring suppressed), pans + zooms to `ns.CloseViewScale` (smooth if `mapSmoothPan`). Chat line: "<short> i/n: giver - zone x, y (quest +N more)". Position resets when the dungeon changes; clamps if the list shrinks.
- Version.lua had been left at 0.31.0; now synced with the .toc files.

## v0.31.9-0.31.10 (2026-11-25) - no teammate quest markers on the map
User wants nothing on the map about what other party members have or did. Not tested in game.
- 0.31.9: dropped the gold "?" (my quest that a teammate finished) from `ns.QuestHints`.
- 0.31.10: user still saw a "?", so the whole feature is gone: `Features/MapQuestHints.lua` deleted (both .toc files), `ns.QuestHints` removed from `QuestShare.lua`, "Teammates' quests" section removed from `Options.lua` (options `mapQuestHints` / `mapQuestHintsHas` no longer exist; old saved values are just ignored). **File removed: full game restart, not just /reload.**
- The teammates' quests window, tooltips and sharing in `QuestShare.lua` are untouched. `QuestWhere.lua` comments still mention MapQuestHints (stale, harmless).
- Open: if a "?" still shows, likely candidates are `MapSheetQuests.lua` (my own ready quests, gold "?" at the hand-in on the tile map), Questie, or the old file still cached before a restart. Ask the user for the tooltip.
- Discussed (not built): an Auction House "find upgrades" search reusing CharProgress `Score`/`Weights`/`SLOTS_OF` (move them to a shared GearScore.lua), per-slot queries filtered by armor type + level + usable, scored and ranked by gain / gain per gold, TSM prices optional. First step: `/dump QueryAuctionItems` and `/dump C_AuctionHouse` at the AH to see which API Forever has.

## v0.31.1-0.31.8 (2026-11-24) - window fit, Forever talents, gear tooltips
None of this tested in game yet (no Lua on this PC, no syntax check run). User reloaded into 0.31.8 at the end.
- `Options.lua` (0.31.1): window height capped to `UIParent:GetHeight() - 40`, re-fitted on every open; plain tabs build into a ScrollFrame (scrollbar hidden when it fits). Full-width edit boxes narrowed by `SCROLL_W`.
- `ProfCap.lua` (0.31.2): Fishing cap 150 + in Booty Bay -> waypoint on Old Man Heming (sells "Expert Fishing - The Bass and You"); QuestieDB NPC 2626, falls back to a name search. ID from memory, unconfirmed.
- `CharProgress.lua` (0.31.3): **Forever talents are the modern C_ClassTalents/C_Traits tree** (old GetTalentInfo reads nothing -> everything looked unspent). `ReadTraitTalents`: trees split by posX gaps (Leatrix_Plus `TalentSummary` does the same), tiers = distinct posY per tree, names from `TREE_NAMES`, unspent = `C_Traits.GetTreeCurrencyInfo` quantity. Old API kept as fallback. TRAIT_* events refresh.
- `ProfCap.lua` + `AmmoWarn.lua` (0.31.4): hunters get "Mark closest Ammo vendor" in the portrait menu (`ns.GuideToAmmo`, falls back to General Goods).
- `CharProgress.lua` (0.31.5-0.31.8), gear help for a user new to stats:
  - "Best stats" now shows the plan's plain `build.stats` ranking; the per-point weight ranking (Crit > Hit > Mp5 > Agility) misled.
  - Item tooltip verdict (option `charProgressTooltip`): "P13: upgrade +12% over your Hands" / about the same (+1%) / worse -8%. Same `Score` as bag upgrades. Too-high-level items still compared ("once you're level N"); other red lines = no line. Hold Shift: per-stat breakdown for both items (MODIFIER_STATE_CHANGED -> `GameTooltip:RefreshData`).
  - Armor now weighted 0.02/pt when the weights have none (plain white items scored 0).
  - `TextBonuses`: green "Equip: +N attack power / crit % / hit % / mp5..." lines parsed from `C_TooltipInfo.GetHyperlink`, since GetItemStats often misses them (Pawn reads them).
  - Stat tags (option `charProgressStatTags`): each "+N Stat" / "Equip:" line gets best (first in plan ranking) / good (rest of ranking, crit, hit, mp5) / a little / useless (< 15% of main stat per point).
- User compared with **Pawn** (installed): Pawn's hunter scales are classic ones that value Strength/Int; Barbaric Loincloth (+3 Str +2 Int, 25 armor) vs Handstitched Leather Pants (+1 Agi, 48 armor): Pawn +51%, P13 -35%. Explained; not a bug.
- To check in game: talents show 0 unspent and the real split; stat tags + Shift breakdown appear; Heming marker; ammo menu item; long Map tab scrolls.
- Open question: BM crit weight 6.7 per 1% (~2.6 Agility) looks low vs classic rules of thumb; left as is.

## v0.31.0 (2026-11-23) - Character Progression tab
User doesn't know builds/talents/gear and asked for a dumbed-down, character-aware tab, WoW FOREVER info only (no Classic bleed-through). Not tested in game; only a block/bracket balance check (scratchpad python script) was run. **New files: full game restart.**
- `Options.lua`: LAYOUT entries can have `page = "<id>"`; `ns.customPages[id](page, y, width)` (table in Core.lua) draws the rest of the tab. Such a tab shows even without options. Long tab names drop to the small font / wrap. Window min height 560. `ns.SelectOptionsTab(name)`.
- `Features/CharProgress.lua` (tab "Character Progression", first in the sidebar; option `charProgressNotify`; `/p13 build`): scrolling page rebuilt on show / talent / gear / bag / level events. Sections: header (class, race, talent split, unspent), **Do this now** (unspent points + next plan talent, bag upgrades - click equips, trainer due, repair <30%, empty slots), **talent plan** (cycle plans per char `charProgressBuild`; next points with lock check "opens after N points"; points outside the plan; plan talents missing from the live trees are skipped and noted), how to fight, key abilities (have / LEARN / ~lvl), gear (armor by level, weapons, top stats from weights), **where to level** (QuestieDB scan: quests within lvl-2..+3 per zone, race/class/done filtered, dungeon areas from `ns.DungeonList` excluded) + usual zones + dungeons, class summary, at 60, mistakes, Forever changes, general tips.
- Talents: classic API (`GetTalentTabInfo` first string = name, `GetTalentInfo` -> name, icon, tier, column, rank, maxRank; same as RXPGuides uses on Forever). Unspent: GetUnspentTalentPoints / UnitCharacterPoints / level-9-spent.
- Gear score: `C_Item.GetItemStats` x weights. Prefers **RestedXP's Forever stat weights** at runtime (`_G.RXP.statWeights`, `RXP.game == "FOREVER"`, class + level bracket + spec name containing the plan's tree; RXP is CC BY-NC-SA, so it's read, not copied), else the plan's own `weights`. Can't-use = any red line on `C_TooltipInfo.GetBagItem`. Hunter melee weapon DPS x0.15.
- Trainer visit: TRAINER_SHOW -> per-char level in `charProgressTrainer` (class trainer = `IsTradeskillTrainer` false, or NPC tooltip title contains the class name). "Due" = an even level passed since.
- **No weapon-skill check: Forever replaced weapon skill with Expertise.**
- `Features/CharProgressData.lua`: all 9 classes (roles, intro, armor, weapons, trees, builds with ordered `points` "Talent Name N", abilities, gear, endgame, mistakes, Forever changes), zones per faction, dungeons (incl. Forever's new ones), general tips. Sources: Blizzard dev notes/hotfixes, timesaver (Maxroll/Method/Wowhead builds), method.gg, warcrafttavern, wowforeverbuilds, kami-labs, warcraft.wiki.gg (Nov 2026). Weakest: Warlock/Priest level orders are sequenced by us inside kami-labs' level ranges; Arms/Prot warrior ranks are our fill-in on Method's order; caster ability learn levels marked "?" are unconfirmed for Forever.
- To check in game: tab builds without error; talent names match (missing ones show grey "not in your trees"); RXP weights are found ("RestedXP weights: ..." after Best stats); `KnowsSpell` (C_Spell.GetSpellInfo by name + IsPlayerSpell) is right; QuestieDB zone counts look sane.

## v0.30.42 (2026-11-23) - dungeon quest counts in the picker, more visible pins
User: the dungeon pins didn't show clearly; wanted a count per dungeon in the picker. Not run by a Lua interpreter or tested in game yet (a Python Lua parser install was blocked).
- Scan: now ONE chunked pass over QuestieDB for all dungeons at once (`keyOfArea` area -> key; spawn caches hold a set of dungeon keys). `questsOf[key]` for every dungeon, `questsOf.ready` when done. `StartScan(onDone)` queues callbacks (Report, picker refill, button update).
- `Entries(d)` takes any dungeon (default Chosen), cached per key in `cacheOf` for 3 s (`wipe(cacheOf)` invalidates), returns `entries, counts`; counts gains `now` (takeable now, no `WhyCantTake` reasons).
- Picker rows: count on the right (gold = some takeable now, grey = all locked, dim 0 = none, "..." while scanning); row tooltip with now / not yet / in log / done. COLW 200 -> 225.
- Map button shows "<short> N" (width 96 -> 112), refreshed on quest events / map open.
- Pins: SIZE 22 -> 30; dark disc + gold ring (TempPortraitAlphaMask tinted) and an ADD gold glow pulsing (Alpha anim, BOUNCE). Greyed pins: grey ring, no glow.

## v0.30.40 - v0.30.41 (2026-11-23) - Party button on the map, dungeon quest pins
Not run by a Lua interpreter (none on this machine) or tested in game yet. New files: full game restart needed.

**Party button (`Features/MapPartyCycle.lua`, option `mapPartyCycle`, Map > Finding yourself, default on)**
- Shown on the map button row (order 20) only while in a group. Left-click centres on the next member (party1..4, or the raid minus you), then back to you; right-click goes backwards. Label = who is centred; resets to "Party" when the map closes or the roster changes. Members with no readable map position are skipped. Keeps the current zoom.
- `MapCenterKey.lua`: `CentreOnPlayer(zoomIn, unit)` takes a unit now (default "player") and returns true/false; new `UnitMapPos(unit)` (exported `ns.UnitMapPos`) does the secret-value-safe position read. Middle-click behaviour unchanged except it now bails before switching maps if your position can't be read.

**Dungeon quest pins (`Features/MapDungeonQuests.lua`, option `dungeonQuests` toggleButton + saved `dungeonQuestsWhich`, Map > Dungeon quests, `/p13 dungeon`)**
- "Dungeon" map button (order 37; right-click clears) or the options "Pick..." button opens our own picker frame (19 dungeons + 6 raids + None; not in UISpecialFrames on purpose - taint).
- Which quests: one chunked pass (300/frame) over `LibQuestieDB.Quest.GetAllIds()` (since v0.30.42 for all dungeons at once), cached per session: `zoneOrSort` in the dungeon's area ids (hard-coded list incl. sub-areas 100xx), or objectives whose kill NPCs / objects / kill-credit NPCs spawn there, or items that mostly (>= half of their droppers) drop there.
- Per quest: skip done / in log / race / class / exclusiveTo / requiredMaxLevel; else `ns.QuestNextStep(id)` (new export in `QuestWhere.lua`, wraps `NextStep`) -> pin the giver of the first takeable quest of its chain (`ns.QuestGiverPoints`). Greyed = `ns.WhyCantTake` has reasons. Rendering copied from `MapQuestHints.lua` (grouped by giver, RaiseLayer, click = waypoint + supertrack).
- Unknowns: QuestieDB may contain removed quests (stray pins); dungeon-internal givers depend on the area map.

**Open: taint error "GetAuraDataByIndex(): Auras cannot be accessed when secret while tainted by 'P13Tweaks'"** (2026-11-23 02:22, at a level-up). Both stacks end in the Blizzard objective tracker (EditMode `UpdateLayoutInfo` -> tracker -> `Blizzard_MawBuffs` `ShouldShowMawBuffs`). So the tracker's state was tainted earlier by our code. Suspects: `C_SuperTrack.SetSuperTrackedUserWaypoint` (MapRoute/ProfCap/QuestWhere/MapQuestHints/MapDungeonQuests waypoints), `C_QuestLog.AddQuestWatch` + `SetSuperTrackedQuestID` (QuestShare `SelectInGame`). Asked the user to run `/console taintLog 2` and report the next occurrence; read `_forever_\Logs\taint.log` then. Nothing changed for it yet.

## v0.30.38 (2026-11-22) - map reopens where it was closed (MapMemory)
User report: the zoomed-in map didn't reopen at the same place. Not tested in game yet.
- `Restore()` placed the view with `InstantPanAndZoom` only, which clamps the pan to the game's narrow scroll extents. Now it also does what `SwitchTo` does: `ns.WidenMapLimits(sc)`, sets the normalized scroll directly, `ns.SyncPlayerPin()`, then `AdoptMapView` + `RefreshMapLayers`.
- The single 0.2 s width re-check is replaced: for 1 s after opening, every ScrollContainer `OnSizeChanged` re-restores (next frame, coalesced), plus one unconditional restore at +0.3 s. `MapFrameDrag.ApplyWidth` calls `ns.RestoreMapViewIfOpening()` after its `OnFrameSizeChanged` re-fit (which can reset the view).
- `Version.lua` had drifted to 0.30.7; now matches the .toc again.

## v0.30.34 - v0.30.37 (2026-11-22) - secret-value errors, terrain in open-air dungeons, button row vs coords text
Nothing here was run by a Lua interpreter or tested in game yet.

**Secret-value errors (WoW Forever "secret" values, see open item 6 below)**
- `QuestShare.lua` `OnUnitTooltip`/`OnItemTooltip`: world-cursor tooltips can hand back a secret unit/name; skip if `issecretvalue`, `UnitIsPlayer` pcall'd. Teammate progress lines just don't show on such tooltips.
- `TaggedMarks.lua`: `UnitGUID` returns secret GUIDs -> "indexed assignment with secret keys". No more GUID set: `TaggedTargets()` collects the teammates' target TOKENS (`party1target`...) and each nameplate is matched with `UnitIsUnit(plate, token)`; every unit call goes through `Yes()` (pcall, secret = no). **Unconfirmed**: if `UnitIsUnit` is itself secret in combat, the skulls won't show mid-fight (no error) - needs another approach then.

**Real terrain in open-air dungeons/raids (option `mapTerrainDungeons`, Map > Look, default on)**
- `tools/gen_terrain_data.py`: new `DUNGEONS` table (world id -> .wdt FDID, name), written as `ns.TerrainDungeons` in `MapTerrainData.lua`; asserts every tile picture of a listed dungeon is in the local client. EK/Kalimdor/Zephras output unchanged.
- WDT FDIDs and instance types came from the client's own `Map.db2` (FDID 1349477; locale-specific in root, some BLTE blocks encrypted 'E' -> zero-filled; WDC5, string offsets needed a -352 fix-up). Probe scripts were in the session scratchpad, not the repo.
- Survey of every dungeon/raid (tiles rendered to images and looked at): WMO-only instances have no terrain tiles at all (WC, BRD, BRS, MC, Onyxia, Gnomeregan, Uldaman, Maraudon, RFC, DM, Stockade, BFD, ST). Indoor ADT ones only show the ground ABOVE them (Scholomance = Caer Darrow, Deadmines, SFK, BWL, Naxx, RFD, Starfall Barrow Den, Karazhan Crypts, Hall of Thanes, Shadow Hold) - excluded. Caverns of Time, Nightmare Grove, Excavation Site have tiles missing locally - excluded. Included: RFK, Scarlet Monastery, ZF, ZG, Strat, AQ20, AQ40 and Forever's 2720/2784/2789/2791/2804/2807/2853/2856/2902/2959/2999.
- `MapTerrain.lua` `Bounds()`: also accepts `UIMapType.Dungeon` maps when `GetWorldPosFromMapPos`'s instance is in `ns.TerrainDungeons` and the option is on (option change wipes `boundsCache`/`segCache`). **Unconfirmed**: that the game returns world positions for dungeon uiMaps; if not, they just stay painted. Test in ZF/Strat.

**Map button row vs coordinates text (`Core.lua` `BottomBarClearance`)**: the old test only lifted above WIDE bars (>150); the game's "Player: x, y" coord text (moved into the map's bottom edge by Leatrix Maps, or the game's own when Leatrix is off) is a narrow frame, so `buttonLift` stayed 0. Now: any shown frame < 60 tall overlapping the row's own x-range at the bottom, plus `WorldMapFrame.overlayFrames[*].PlayerCoords/CursorCoords/CrosshairCoords` checked directly. Unconfirmed.

Note: zone levels on hover come from Leatrix Maps ("Show zone levels"); the user had Leatrix Maps disabled - not our bug.

## v0.30.27 - v0.30.33 (2026-11-22) - maximized map fills the screen, cave view opt-in, button row clears Leatrix bar
Tested by the user in game via screenshots (`offcenter.png`, `offcenter2.png`, `badbuttons.png` on the desktop) and the `mapSizeLog` dump.

**Maximized map fills the whole screen (`MapFrameDrag.lua`, option `mapFullWidth`, label now "Maximized map fills the whole screen") - USER-CONFIRMED.**
- Root cause found from measurements: after sizing the window to the screen, the game's `TitleCanvasSpacerFrame` (67 units tall at the top of the window) is see-through in its upper part while maximized (title/NineSlice/TopTileStreaks hidden), so the game world showed above the black button bar. Window top 960, close button top 914.
- Fix: while maximized the window is UNCLAMPED (`SetClampedToScreen(false)` - clamping pushed it back), sized screen W x (screen H + gap) and anchored `TOPLEFT` to UIParent `TOPLEFT` at `+gap`, gap = window top - CloseButton top - 2 (capped at the spacer height). Clamp restored when leaving maximized.
- Re-applied on: OnShow (+1 frame), `SynchronizeDisplayState`, `UpdateUIPanelPositions`, `UpdateMaximizedSize`, the window's OnSizeChanged, DISPLAY_SIZE_CHANGED / UI_SCALE_CHANGED. `applying` guard stops recursion. Calls `f:OnFrameSizeChanged()` after a size change so the map re-fits.
- Diagnostic: `/p13 mapsize` and an AUTOMATIC record 1 s after the maximized map shows -> `P13TweaksDB.mapSizeLog` (frame, scroll, child, every keyed child of the window/BorderFrame, `buttonLift`). TEMPORARY - remove the auto-record (`AutoRecord` in the PLAYER_LOGIN block) once nothing else needs it.

**Cave view is opt-in (`MapTerrain.lua`)**: no longer switches on by itself indoors. `cave.userOn` (was `userOff`): the Cave view button toggles it; the choice holds while indoors (also across closing/reopening the map) and resets on going outside. Unconfirmed in game.

**Map button row clears other addons' bottom bars (`Core.lua` `LayoutMapButtons`)**: `BottomBarClearance` looks for a shown, wide (>150), short (<60) frame touching the bottom-left of the ScrollContainer among the children of WorldMapFrame / ScrollContainer / BorderFrame, not ours, and lifts the row above it (`ns.mapButtonLift`). Re-laid on map OnShow (+0 and +0.5 s) and OnSizeChanged. The bar was **Leatrix Maps' "Show coordinates"** footer (game's own coords moved into a strip; `Leatrix_Maps.lua` ~6988). The user is turning that option off (`/ltm`); unconfirmed whether the lift worked while it was on.

## v0.30.8 - v0.30.26 (2026-11-22) - map zoom/centring rework, perf pass, debug switch fixed
Nothing here was run by a Lua interpreter (none on this PC); the user tested in game and reported. Debug traces are read from `.../_forever_/WTF/Account/69863589#1/SavedVariables/P13Tweaks.lua` (`mapDebugTrace`) after the user `/reload`s.

**The lag that grew with use was the saved debug switch**: `mapDebug = true` had been saved between sessions, so trace lines were formatted every frame and `mapDebugLog` grew without limit (650 KB). `mapDebug` (+ Log/Tiles/Funcs) is now SESSION-ONLY: cleared at login in MapSeamless.lua. Turn it on for one session with `/run P13TweaksDB.mapDebug = true`, reproduce, `/reload`, read the trace. The two big debug blocks in MapSeamless's poll were removed.

**Options (Map > Zooming)**: removed `mapZoomSmooth`, `mapZoomStep` (wheel zoom is a fixed 40% per notch = `ZoomStep()` 1.4, glide rate fixed 10.5/s, eased in LOG space) and the old game-zoom-level versions of zoom step / extra zoom (MapSeamless RefineZoomLevels/AddExtraZoomIn deleted). `mapExtraZoomIn` is back and now works with the tile-map zoom (raises `Limits()` hi in MapSheetZoom.lua). Saved keys cleared at login. `mapBorderHide` (gold border when maximized) default now OFF (border shown).

**Perf pass**: `ns.SigSame(store, ...)` in Core.lua replaces per-frame signature STRINGS in MapQuestHints, MapDraw, MapRoute, FlightPoints, MapTerrain, MapSheet, MapSheetQuests. `ns.RefreshMapLayers()` stamps `ns.layersStamp`; the layers' own OnUpdate checks skip if it already ran this frame. MapSheetZoom skips the three redraw calls when the view is at rest (`wrote` flag). MapTerrain re-hides the painted map at most 5x/s when unchanged. CheckMapLevels has a same-view early-out (0.5s) and HideGamePin runs 10x/s.

**Tile-map zoom (MapSheetZoom.lua) fixes - all found from traces**
- Stale game zoom target pulled finished zooms back out: `sc.targetScale = ownS` is synced EVERY frame; a zoom request only counts when `goalS == ownS`.
- Pan requests are no longer detected by comparing the game's pan target with the view (the game clamps/re-clamps targets, which looked like a request and slid the view off after a centre-on-me). Now `HookPanTarget()` hooks `SetPanTarget`; calls made while `ours` (via `PutPanTarget`) are ignored, any other call sets `pendX/pendY`, consumed as a request in Frame. Pending is cleared on drag, mouse release, map switch (`OnMapSwitch`), Adopt, and the 0.5s after a switch.
- `Limits()`: on a zone/continent that has a parent (seamless on) the zoom-out floor is 0.25x of min (was 0.8x) so notches between the map's own limit and the hand-over are not thrown away (the wheel "stall" while zooming out).

**Centre on me (MapCenterKey.lua + MapSheetZoom FlyTo + MapSeamless CheckMapLevels)**
- Level switches are allowed DURING a fly-to but only DOWN, chosen by the flight's DESTINATION (`ns.SheetZoomFlying()` returns tu,tv), view not clamped into the child (`EnterChild(..., free)`); the "wait until the glide has arrived" gate and up/sideways switches are skipped while flying.
- Close-up is the same everywhere: `CloseScaleOn(sc, cur, playerMap)` = the 800-yard view of the player's own map expressed on the map being shown (NO map cap; `FlyTo` clamps with `Limits()` incl. extra zoom-in). On each hand-over `OnMapSwitch` retargets `fly.finalS` via `ns.CloseViewScale(newMap)` (uncapped, then `Limits()`). World map (no world coords): aims for `hi` until a hand-over retargets. Fixed: stopping short, zooming back out after arriving, two different close-up sizes.
- Trace lines added: `FLY retarget ...`, `FLY arrived ...`.

**Unconfirmed (user to test)**: last fix (same close-up from every start map incl. extra zoom-in), the SetPanTarget-hook request detection (check nav bar + drag still work), the perf idle-skips (if a layer lags behind at rest, loosen). 


## v0.27.50 - v0.30.7 (2026-11-22) - real-map polish: flicker SOLVED, tiles from the client, drawing features, window options
Nothing here was run by a Lua interpreter (none on this PC); the user tested in game and reported. New files in BOTH .tocs (full game restart needed once): `Features/MapDrawMinimap.lua`, `Features/MapFrameDrag.lua`. New repo tool: `tools/gen_terrain_data.py`.

**Direction change**: the tile-map WINDOW (`MapSheet`, option `mapSheet`) and quest areas on it (`mapSheetQuests`) are PARKED - default off, and a one-time migration (`sheetParkedV1`) switched them off for existing saves. Work now goes into the REAL world map. The "native quest areas" task above is still open but belongs to a future session (and the real map's own quest pin should simply work, no workaround needed).

**SOLVED - map-level-switch flicker (the pinned bug)**. Root cause, found with an ordered trace of every call on the arrow pin: the arrow is a native `UnitPositionFrame`; `SetPinSize` only STORES the size and flags "needs full update" - the arrow is rebuilt in `Refresh()`. `SetMapID` runs a `Refresh` with the OLD zoom's size, our correct size only took effect at the NEXT `Refresh` = the next frame, so one frame drew the old size at the new zoom (giant arrow). Fix: `ns.SyncPlayerPin` (MapSeamless.lua) calls `playerPin:Refresh()` right after `OnCanvasScaleChanged`. It also removes a one-frame lag during normal zooming. Other fixes found on the way: our own icon layers (flight points, town icons, quest hints, route) placed themselves from their own OnUpdate, unordered against the map's -> `ns.AddMapLayerRefresh(fn)` / `ns.RefreshMapLayers()` in Core.lua, called in the same frame as every switch and every scale write; `ns.OnMapSwitch` re-syncs the game's zoom/pan TARGETS (SetMapID resets them, MapSheetZoom took the reset for a "request" and glided). Diagnostics (pindebug, switchhide, trace) were removed. LESSONS: (1) values read from Lua can all be right while the native widget draws stale state - trace call ORDER, not just values (`GetTime()` is frame-cached, so lines with equal time are one frame); (2) hiding for exactly N frames (`switchhide 1 1`) tells how long a glitch lasts.

**Terrain tiles now come from the CLIENT, not a listfile** (`Features/MapTerrainData.lua`, regenerate with `python tools/gen_terrain_data.py`, `--check` compares). The generator reads the local CASC storage (`<WoW>/Data/data/*.idx` v7 + `data.NNN`, BLTE, the build's encoding + root (TSFM v2, 17-byte block headers, no-name-hash flag at +12)) for the Forever build (`wowf` in `.build.info`), takes each world's `.wdt` (FDIDs: azeroth 775971, kalimdor 782779, 2991 -> 7198644; from the community listfile) and uses MAIN flag 1 = has terrain, MAID field 7 = minimap picture FDID; tile key = col*64+row with col = index%64, row = index//64. Result: 736 + 988 + 72 = 1796 tiles, exactly the client's. The review found the old data had 136 extra EK tiles (the blue block west of the coast, ids 317682-320024) and 30 extra Kalimdor tiles (cols 45-50, rows 12-16), and that my old ID-range filter had wrongly REMOVED 33 real EK tiles (ids 5312909-5313777). Every tile present in both had the right picture. The user dislikes hiding tiles by heuristics ("it may hide features") - a zone-area filter and an Alt-hide tool were tried and removed; keep the data authoritative.
- `MapTerrain.lua`: terrain also on the WORLD map (Azeroth): `Segments(mapID)` = one segment per continent via `C_Map.GetMapRectOnMap`; a continent map also draws the other continents beside it (otherwise their tiles vanished when you zoomed into one). `DrawSegment` takes an affine (ox, oy, kx, ky). Zone names also label continents on the world map.
- Backgrounds: an opaque fill (`seaTop`) INSIDE the tile layer under the tiles hides a brown gradient the game draws above the old flat fill (the "halo"). Option `mapTerrainBlackSea` (black ocean). Additive "see-through" tiles were tried and REMOVED: ADD blending lightens the land over any non-black background, and the tile pictures have no alpha (real transparency would need converted copies of ~1800 pictures).
- One-time migration `terrainReviewV1` (Core.lua) turned the black ocean OFF and opacity to 100 for the user's tile review; they can tick black ocean again in /p13 > Map > Look.

**Map window / memory**
- `MapMemory.lua`: one saved view PER WINDOW SIZE (`P13TweaksDB.mapStates.win/.max`, `mapState` = latest); reopening restores exactly; a size with no saved view falls back to the other's visible AREA (vw/vh fractions). Placing the view calls `ns.AdoptMapView()` (MapSheetZoom) so the zoom code does not glide to it. Re-restored once if the pane width changes within 0.2 s of opening.
- `MapFrameDrag.lua`: drag the Map & Quest Log window by a title-bar strip of our own (NOT the game's `BorderFrame`: giving it the mouse blocked every click on the map - lesson learned), position saved (`mapFramePos`), re-applied after the panel manager (hooks `UpdateUIPanelPositions`, `SynchronizeDisplayState`, OnShow); not while maximized. Option `mapBorderHide` hides the gold border (`BorderFrame.NineSlice` + keys containing "Border", sticky SetAlpha hook) ONLY while maximized; `mapFullWidth` stretches the maximized map to the screen width. UNCONFIRMED in game: the frame names / that the map re-fits after the width change. A "quest log on the maximized map" feature was built and REMOVED at the user's request (it left the windowed layout wrong); if retried, record the panel's anchors/width/level BEFORE the first change and restore all three.

**Drawing**
- `MapDraw.lua`: lines are kept through /reload and logout (`mapDrawKeep`, own lines only, per character, full-precision text; group lines come back via the existing resend); Alt + left-drag ERASER (`mapDrawErase`): cuts the part of your own lines inside a circle (exact segment/ellipse clipping in the line's own map coordinates, `ns.MapPoint` for lines drawn on another level); on release the old lines are withdrawn (`U^id`) and the pieces sent as new lines; Alt + wheel sets its size (4-60 px, `mapDrawEraser`). Not wired into the (parked) tile-map window.
- `MapDrawMinimap.lua` (option `mapDrawMinimap`): the same lines on the minimap. World points cached per stroke (`C_Map.GetWorldPosFromMapPos`), projected each frame around you (X north, Y west; rotated by facing when `rotateMinimap`), cut at the round edge, brush width from `ns.SheetDraw.thicknessOf`, joint dots for thick lines. Minimap width in yards per zoom: standard table, indoor/outdoor detected the HereBeDragons way (set zoom +-1, see which saved zoom followed). UNCONFIRMED in game: scale, rotation direction, alignment.

**Cleanup done**: `/p13 pindebug`, `switchhide`, `mapregions`, `tileshow`, the mapDebugTiles recorder stays only as an old debug aid (Shift hover with `mapDebug` on). Saved keys of removed features are cleared in Core.lua's cleanup block.
**Open / ideas**: verify the three UNCONFIRMED items above; a shared `ns.OnMapSizeMode` hook for maximize/minimize (the user was asked what they want to happen on the swap, no answer yet); native quest areas (see previous section); `MapSeamless` still carries dead wheel-driven code.

## v0.27.15 - v0.27.49 (2026-11-22) - tile map window: fullscreen, drawing, quest areas. OPEN: native quest areas
The game the user plays is **`_forever_`** (WTF path `.../World of Warcraft/_forever_/WTF/Account/69863589#1/SavedVariables/P13Tweaks.lua`), a Mists-style client (UI map ids are the Classic-Era ones: Barrens 1413, Kalimdor 1414, EK 1415). `_classic_` also has a copy of the addon but is not what is played.
Chat can't be copied by the user: every diagnostic command writes into `P13TweaksDB` (saved on /reload) and the next session reads it from the file above (`sheetQuestsLog`, `blobTestLog`).
Everything here was only tested by the user in game; no Lua interpreter on this PC.

**Done and working (user-confirmed unless noted)**
- **Tile map window (`MapSheet.lua`)**: fullscreen by default (option `mapSheetFull`, off = 80 % movable window). Hook API for other files: `ns.SheetHooks` (called every frame with view, cx, cy, zoom, w, h, world) and `ns.SheetMapToTile(mapID,u,v)`.
- **Shift+drag drawing on the tile map** (shares `MapDraw.lua`'s strokes with the normal map; stored on the continent map `CONTINENT_MAP = {[0]=1415,[1]=1414}`; Zephras Isle has no id so no drawing there). `ns.SheetDraw` is MapDraw's API for it.
- `MapDraw.lua`: points are taken every 3 screen px (was a fixed share of the map) and thinned at 300 points; finished lines are simplified (Ramer-Douglas-Peucker, 1.5 px) before sending; colour ring (Shift + hold right button: ring of 8 round swatches, middle shows current colour; saved `mapDrawColor`); Shift+wheel = brush size (3 sizes 2/4/8 px, stops at the ends, round preview; thickness travels in a separate `T^id^th` message older versions ignore); round dots at joints for lines >= 4 px; lines fully opaque; each line has its own draw-layer slot so later lines are on top (64 slots, `SlotLayer`); debug readout of point counts (option `mapDrawDebug`).
- Options added (all in /p13 > Map): `mapSheetFull`, `mapDrawPicker`, `mapDrawDebug`, `mapSheetQuests`, `mapSheetQuestsNative`; `mapSheet` and `mapSheetQuests` also listed now.
- **Quest areas on the tile map, OUR OWN shapes (`MapSheetQuests.lua`, new file - needed a full game restart)**: tracked quests (C_QuestLog watches, falls back to the whole log; `/p13 sheetquests` explains what it found) -> QuestieDB spawn points (`ns.QuestObjectivePoints(id, true)` = all points, `ns.QuestAreaPolys(id)` = `triggerEnd` outlines, in `QuestWhere.lua`) -> clustered (190 yd) -> convex hull, padded, corner-rounded (Chaikin) -> filled with horizontal strips + 2 px edge, blue like the game's. Ready quests get a gold "?" at the hand-in. User verdict: matches Questie, **does NOT match the game's own data**.

**OPEN - what the user actually wants: the GAME's native quest highlight (the blue area on the normal world map) on the tile map.** The user will probably restart this from the beginning in a new session.
What is known (all from user screenshots + logs):
- The game draws them with a `QuestPOIFrame` widget (the pin template `QuestBlobPinTemplate` is one; `CreateFrame("QuestPOIFrame", nil, parent)` WORKS here). Its methods on this client: `DrawBlob(questID, isObjective)`, `SetMapID` (NOT `SetUiMapID`), `GetMapID`, `SetFillTexture/SetBorderTexture/SetFillAlpha/SetBorderAlpha/SetBorderScalar`, `EnableMerging`, `EnableSmoothing`, `SetMergeThreshold`, `SetNumSplinePoints`. Blizzard's own source is NOT on this PC (look it up online: Blizzard_WorldMap / QuestBlobDataProvider / `QuestBlobPinMixin` - `QuestBlobPinMixin` global exists, so its code can be read in game with `/dump` or by `debug` of the function).
- The widget draws the right KIND of shape (wide flat rectangle(s) for "The Disruption Ends", quest 872, uiMap 1413) but placement/size is erratic. On the tile map all 18 frames drew tiny shapes bunched at the far upper right of the screen. A tiny shape was seen in the sky in the first standalone test.
- It ignores the frame's OWN scale (shape kept its size when zooming) but seems to follow parents' scales. Huge frames (4864 units wide) failed.
- Standalone tests (`/p13 blobtest`, `blobtest2`, `blobtest3` in `MapSheetQuests.lua`; boxes with a red dot at the middle of QuestieDB's spawn points): the shape drew correctly INSIDE the box only for parent scale 2 (frame 165x110) and parent scale 0.5 (frame 660x440); NOT for scale 1 (several variants: explicit size / anchors / drawn at once / 0.5 s later), 1.5, 3. No pattern found (not size, position, order or timing).
- The current native path in `PlaceBlob` (BLOB_W = 165 frame, holder scaled to the zone, drawn once 0.4 s after sizing) still lands in the wrong place. Option `mapSheetQuestsNative` (default true; a one-time migration `nativeQuestAreasV3` set it on) switches it; off = our own blue shapes. Consider setting the default to off if the native path stays broken.
**Ideas not yet tried**
1. Read Blizzard's real code: the quest-blob pin (`QuestBlobPinMixin`, `QuestBlobDataProviderMixin`, how it sizes the pin: canvas size, `OnCanvasScaleChanged`, `SetBorderScalar` use, frame level / `SetIgnoreGlobalPinScale`) - e.g. `/dump QuestBlobPinMixin` or the online FrameXML for this build - and copy exactly what it does.
2. Borrow the game's own pin from `WorldMapFrame` (`WorldMapFrame:EnumeratePinsByTemplate("QuestBlobPinTemplate")` works) and reparent / re-anchor it into the tile map's holder, with `WorldMapFrame:SetMapID(zone)` set behind the scenes; intrusive.
3. Check whether `DrawBlob` is per-frame at all: the widget may keep one shared geometry; test drawing ONE quest in ONE frame at several scales/sizes in the same session and compare with the game's own pin on the normal map.
4. `QuestPOIGetIconInfo(questID)` / `C_QuestLog.GetQuestsOnMap(uiMapID)` give the POI centre per map (no shape) - useful to check where the game thinks the quest is vs QuestieDB's spawn mean (the user says the game's area does not equal Questie's).
Debug commands left in: `/p13 sheetquests` (log of quests, QuestieDB points, frames), `/p13 blobtest`, `blobtest2`, `blobtest3`; strip them when the feature is settled.

## Handover summary (v0.14.4; newest changes are the last bullets of this file, v0.13.5 ... v0.14.4, all untested in game)
**NOTHING from v0.2.0 onward has been run in the game** (no Lua interpreter on this PC; every file was only read back, never executed). Expect load errors on first `/reload`:
turn on `/console scriptErrors 1` and fix what the popups say. Several new files need a full game restart (they were added to the .tocs): MapDraw, MapQuestHints, FollowClick,
TaggedMarks, QuestWhere, Version.lua. Version is kept in THREE places and bumped every update: `Version.lua`, and `## Version:` in both .tocs.
- **Deploy model**: git clone + `link.ps1` junction only (the old copy installer is gone). The friend does `git pull` + `/reload` (restart only when the .toc file list changed).
  Unrelated untracked/modified files in the folder (`Link P13Tweaks.bat`, `Update P13Tweaks.bat`, `.gitattributes`) are the user's own - never committed.
- **Quest sharing** (the big one, `Features/QuestShare.lua`, ~2100 lines, prefix `P13Q`): compact `V` records + cached wording (`T`/`N`), `F` fingerprints with automatic resync (`Y`),
  completed-quest history (`Z`/`K`), end-of-list marker `E`, `P` profile, `D` finished reports; "last known" ghosts of offline teammates; window views: by quest / side by side /
  sync plan / by player; click your quest = track, Shift-click = share; Shift-click a teammate's name = follow. Older versions are still supported (old `Q` format used while anyone is old).
  See the per-version bullets near the end of this file for design details (v0.2.0 ... v0.13.3).
- **Map**: MapDraw (Shift + drag draws, shared, Undo/Clear mine/Clear all), MapQuestHints (markers for quests teammates did / have; gold "?" for my quests they finished,
  at the work area, or the hand-in once I'm ready to turn in), minimap button; Center/Overlay/Draw buttons were removed on request.
- **Other new**: FollowClick (Shift-click portraits / the world / names), TaggedMarks (skull above enemies teammates target), QuestWhere ("how do I get this quest" panel + data helpers).
- **Ideas not built**: PartnerBags (share inventories; design discussed: item id x count lists + fingerprint, "who has X" tooltips, last-known copy), fingerprint-based skip of full lists
  is DONE; per-version compatibility shims could be dropped once both players are on 0.13+.
- **First things to check next session**: (1) any Lua error popups; (2) `/p13 questsdebug` counters while two clients are grouped (are hellos / full lists repeating?);
  (3) does "Synced" appear; (4) map markers (needs QuestieDB); (5) `/p13 followdebug`; (6) nameplates on for TaggedMarks.

## v0.27.1 - v0.27.14 (2026-11-21) - fly-to redesign + OPEN BUG: flicker at map-level switches
- **Fly-to is now ONE combined glide** (v0.27.1, user tested: "looks good"): `ns.FlyTo` just sets `fly = {tu,tv,finalS}`; each frame the goal is that point + final scale and pan and zoom ease together (the old zoom-out / glide / zoom-in phases are gone). Done when within 10 px and 2 % of the scale.
- **OPEN BUG (pinned, see below)**: for ~0.2 s at a map-level switch (e.g. area -> zone zooming out) the player arrow and nearby icons (an anvil) are drawn far too big / ghosted; on the painted map (terrain off) the map itself is drawn oddly instead.
  Happens with every other addon disabled. Ruled out with logs: pin size formula (arrow size x canvasScale is always 27 px, even at the end of `SwitchTo`), the game's player ping (`StartPlayerPing(2)` fires at every `SetMapID`, was suppressed, no change),
  hiding all `EnumerateAllPins` pins for 5 s (no visible change at all - maybe that iterator returns nothing here), terrain overlay, other addons.
  Leading idea: `SetMapID` resets the canvas (scale 0.6956 = game minimum, view centred, new canvas size) and the game lays tiles/pins out for that state in its own passes, a few frames after our `InstantPanAndZoom` write.
  **Next steps**: (1) in `/p13` > Map > Zooming untick "Tile-map zoom and pan" (then separately "Seamless map zoom"), /reload, repeat the zoom-out on the painted map - which one stops it?; (2) try making the game re-lay-out after our write.
- **Diagnostics still in the code (none fixed it; strip before the final version if wanted)**, all in `Features/MapSeamless.lua`: `ns.SyncPlayerPin` / `ns.SyncAllPins` (re-run the pins' `OnCanvasScaleChanged` after we write the scale; called from `SwitchTo` and every zoom frame in MapSheetZoom),
  a `StartPlayerPing` guard on the player pin (skips pings during/just after our switches), and `/p13 pindebug` (toggle; logs SetPinSize / SetPlayerPingScale / StartPlayerPing / SWITCH / MISMATCH lines around level switches into `P13TweaksDB.pinLog`, saved on /reload - read it from
  `.../_forever_/WTF/Account/<acct>/SavedVariables/P13Tweaks.lua`). Facts it taught: the player pin is a `GroupMembersPinTemplate` pin; the game sizes the arrow as ~27 / canvasScale and sets the ping scale to ~0.65 / canvasScale on every zoom step.
- `Options.lua`: `mapSheetZoom` ("Tile-map zoom and pan on the world map") was missing from LAYOUT (so it hid in the Other tab); now first in Map > Zooming. `mapSheet` (the tile-map window) is still unlisted (Other tab).
- Version is now `0.27.14` in `Version.lua` and both .tocs (the options window shows the .toc/loaded number; a full restart refreshes .toc metadata).

## v0.27.0 (2026-11-21) - MAP REWORK: tile-map zoom/pan takes over the real world map
**State when handed over**: the user tested most of this live and said the real-map zoom/pan is "significantly better" than at the start of the session. Still open: some Eastern Kingdoms terrain tiles look wrong,
and the fly-to (middle-click centring, v0.27.0) was written last and NOT yet tried. New files in both .tocs: `Features/MapSheet.lua`, `Features/MapSheetZoom.lua` (a FULL game restart is needed once).
Debug aid still on in the user's saved settings (`P13TweaksDB.mapDebug = true`): writes `mapDebugTrace` / `mapDebugLog` / `mapDebugTiles` to the SavedVariables file (read it from
`.../_forever_/WTF/Account/<acct>/SavedVariables/P13Tweaks.lua`; the user `/reload`s to flush it). Turn it off with `/run P13TweaksDB.mapDebug = false`.

**Why the rework**: the game's ScrollContainer fights any addon that moves the view. Traces showed it clamps the view to its own narrow limits (`sc.scrollXExtentsMin/Max`, `scrollYExtentsMin/Max`; at low zoom only about +-0.07 around the
centre) and pulls it toward (0.5,0.5) EVERY frame in its own OnUpdate; its wheel handler also moves the view before an addon hook can run. Wrapping `CalculateScrollExtents*` did nothing (never called while zooming).
Lesson learned the hard way: test switches set with `/run P13TweaksDB.xxx = true` PERSIST between sessions (`mapNoEdgeRoom` silently kept the whole edge-room fix off for several versions); MapSeamless now clears
`mapNoEdgeRoom/mapNoSteer/mapNoHold` at login. Never leave a persistent test switch as the only way to disable something.

**The design that works (MapSheetZoom.lua, option `mapSheetZoom`, default on)**: WE own the view. Our state (ownX/ownY/ownS = centre in 0-1 map coords + canvas scale) is written to the map EVERY frame in a
`sc:HookScript("OnUpdate")` (hooks run AFTER the game's own update, so our write is what's drawn): scale via `sc:InstantPanAndZoom(s, x, y, true)` (only when it changed), position via
`sc:SetNormalizedHorizontalScroll/VerticalScroll`, and `ns.WidenMapLimits` (MapSeamless `WidenLimits`: adds EDGE_ROOM = 0.5 to the game's limit fields right after the game recomputes them; it remembers what it wrote so it never adds twice).
- Wheel: `sc:SetScript("OnMouseWheel", OnWheel)` REPLACES the game's handler (original saved; switching the option off restores it, a /reload restores the MapSeamless hook). Smooth exponential zoom (STEP 1.3, SMOOTH 14), the spot under the cursor stays fixed.
- Drag: detected by us (button down on the map + cursor moved > 3 px, or the game's `IsPanning()`); the view follows the cursor with no limits. Hands off the game's targets while the button is down (resetting them made the game never notice the drag = "gobbled pans").
- Requests: we keep the game's `targetScrollX/Y/targetScale` equal to our own state; a target that differs is someone else's request (middle-click, nav bar...) and we glide there ourselves (PAN_SMOOTH 12). Map id changed (not by us) = `Adopt()` what the game shows.
- Overlays: after writing, calls `ns.RedrawMapDrawings()` (MapDraw) and `ns.RefreshMapTerrain(false)` in the same frame (their own updates ran before ours = one frame at the old zoom = flicker).
- Hooks other files use: `ns.sheetZoomActive()`, `ns.OnMapSwitch(old,new,oldScale,newScale)` (carry zoom state across a level switch), `ns.CancelSheetZoom()`, `ns.FlyTo(u,v,finalScale)`.
- **Fly-to (v0.27.0 design, SUPERSEDED in v0.27.1 by one combined pan+zoom glide - see the v0.27.1 section; the three phases below no longer exist)**: middle-click (MapCenterKey `FlyToPlayer`) converts the player's position onto the map being viewed (`ns.MapPoint`, any number of levels) and calls `ns.FlyTo`: close = one glide; far (more than 0.8 view widths) = phase 1 zoom out
  until the trip fits, phase 2 glide, phase 3 zoom in to the final scale (the middle-click close-up scale, or the old one). Wheel/drag cancel it; level switches convert the destination/zooms. Falls back to the old switch-map-then-glide when conversion fails.

**Map levels follow the view (MapSeamless `CheckMapLevels`, runs after our frame step)**: zone/continent switching is no longer wheel-driven. (1) view 10 % wider than the whole map (`ParentScaleFromChild <= FitScale*0.9`) -> parent, same view;
(2) middle of the view over a neighbouring sibling map (`ChildAt(parent, ...)`) -> that map, same view; (3) on a continent/world, a child that fills the view (`scale >= fit*0.98`) -> that child. All via `SwitchTo`
(which widens limits, places the view exactly, refreshes terrain/drawings, and calls `ns.OnMapSwitch`). Deferred while dragging (`IsPanning`/left button down: a switch kills the game's drag) and while a glide is in flight
(target differs from the view and the view is moving). `ns.MapPoint(from,to,u,v)` converts a point between related maps (parent/child/sibling/ancestors, depth <= 3). The old wheel/CheckZoomIn/CheckEdgePush paths in MapSeamless
are still there but gated off while `mapSheetZoom` is on (they run if the user turns it off).

**Other changes this session**
- MapDraw: strokes are stored per map; `StrokeOn(s, mapID)` converts points onto the viewed map (cached in `s.conv`), so drawings survive level switches. Flicker fix via `ns.RedrawMapDrawings`.
- MapTerrain: draws tiles past the map's own edge (no trimming/0-1 culling, so zones show their neighbours); visible-range culling covers where the view is AND where it is heading (+2 tiles margin); flat deep-blue sea fill
  (`SEA_R/G/B`, a texture on the scroll area) behind the tiles; the game's painted map (detail layers, TiledBackground, MapExplorationPin pins) is hidden with sticky `SetAlpha` hooks (`paintedHidden`) while terrain is on
  (no flicker); `ns.RefreshMapTerrain` is called right after map switches. Debug: with `mapDebug` on, holding Shift over the map records the tile under the cursor into `P13TweaksDB.mapDebugTiles` (col,row,id).
- MapTerrainData: removed tiles whose file IDs belong to other game versions (they draw green or show wrong art): Eastern Kingdoms (world 0) kept only ids <= 400000 (839 tiles left, 373 removed); Kalimdor (world 1) kept only ids 207000-208999
  (1018 left, 87 removed - this also removed the 294xxx block that drew a bogus island east of Kalimdor). Zephras Isle (2991) untouched (72 tiles). Some Eastern Kingdoms tiles may still be wrong - use the Shift recorder.
- NEW `Features/MapSheet.lua`: a standalone "tilesheet" window (`/p13 sheet` or the "Tile map" button in the map's button row; option `mapSheet`): one continuous sheet of a whole continent (buttons: Eastern Kingdoms / Kalimdor / Zephras Isle),
  own smooth cursor-anchored zoom, drag pan, middle-click centres on you, player arrow, tile-under-cursor readout. This is the prototype whose feel the user loved; MapSheetZoom ports its maths onto the real map.
- Version bumped 0.20.0 -> 0.27.0 across `Version.lua` and both .tocs.

**Not done / ideas**
- Zone-level markers (quests etc.) only exist on the zone map you're in; panning over a border swaps them (game design). A bigger fix = draw our own marker layers on the sheet.
- MapSeamless still carries the old wheel-driven code (dead while mapSheetZoom is on): clean it up once the new zoom is final. The `mapDebug` code (traces, `mapDebugLog`) can be trimmed too.
- Fly-to tuning knobs: "far" threshold 0.8 view widths, zoom-out margin 1.5x, PAN_SMOOTH/SMOOTH. Untested.
- If the zoom ever misbehaves: `/p13` -> "Tile-map zoom and pan on the world map" off, then /reload.

## v0.20.0 (2026-11-20) - hunter low-ammo warning (untested in game; new file in both .tocs, needs a FULL restart)
- `Features/AmmoWarn.lua`, option `ammoWarn` + `ammoWarnLow` (toggleNumber, default on, threshold default 100), /p13 > Combat > Spells.
- Hunters only. Reads ammo slot 0 (`GetInventoryItemID/Count("player", 0)`); only warns if a bow/crossbow/gun is equipped in slot 18 (item class 2, subclass 2/18 = arrows, 3 = bullets). Clients without an ammo slot (MoP) never warn.
- Checks on `PLAYER_ENTERING_WORLD` and `UNIT_INVENTORY_CHANGED` (player). State machine ok/low/out: warns once when crossing to low, again at out; resets when back above the threshold. Warning = chat line + `UIErrorsFrame` text + raid-warning sound.
- `Version.lua` was out of sync (0.19.4 vs .toc 0.19.5); all three now 0.20.0.
- If it never warns: check script errors, `/dump GetInventoryItemID("player",0)`, and whether ammo count changes fire `UNIT_INVENTORY_CHANGED` on Forever (else add `BAG_UPDATE_DELAYED`).

## v0.19.5 (2026-11-20) - map drawing fade now OFF by default
- `mapDrawFade` default changed true -> false in `Features/MapDraw.lua` (lines stay until Clear mine / `/p13 mapdraw clear` / reload). Saved values are kept, so existing users may still have fading on. Untested in game.
- OPEN, unresolved: user reports map lines "draw themselves again" after being removed. Read all of MapDraw.lua and found no path that re-adds a removed line. Candidate causes: (1) Clear all (`A`) doesn't stop a teammate's queued stroke pieces / pending 3 s resend arriving afterwards; (2) pressing Clear mine while a stroke is still being drawn (`current` is no longer in `strokes` but still gets sent by EndStroke); (3) not MapDraw (demo lines, second client of same character, other addon). Asked the user how they remove lines, solo vs group, and whose colour; `/p13 mapdraw debug` after it recurs shows stroke count. No code changed for this.
- Not ours: a Questie taint error on `GetAuraDataByIndex` (Blizzard_MawBuffs via the objective tracker) was reported; fix is updating Questie or disabling its tracker.

## v0.19.0 - v0.19.4 (2026-11-19) - SkillLog + portrait menu icons (SkillLog ran once in game: one bug found and fixed)
- `Features/SkillLog.lua` (new file in both .tocs, needs a FULL restart). Options `skillLog` (toggleText, names default "Sinister Strike") and `skillBeacon` (off by default), in /p13 > Combat > Spells.
  `UNIT_SPELLCAST_SUCCEEDED` for "player" -> `P13TweaksDB.skillCounts[name]` + `P13TweaksDB.skillHistory` (last 500 `{time, name}`; written to SavedVariables only on /reload or logout).
  Beacon = 8x8 square at screen top-left, colour = total casts as RGB (r*65536+g*256+b), for an external program that samples that pixel (windowed/borderless only; read-only, no input to the game).
  `/p13 skills` prints totals. Sinister Strike has no cooldown (only GCD), so it logs casts, not "off cooldown".
- v0.19.1 fix: option key `skillLog` is the toggle (a boolean in P13TweaksDB) - the cast list had the same key and crashed `table.insert`; renamed to `skillHistory`. Lesson: option keys share P13TweaksDB with any data tables.
- v0.19.2-0.19.4 (`Features/ProfCap.lua`): portrait right-click menu got "Mark closest Bank" (`GuideToBank`, skillLine "BANK", `/p13 bank`) and icons on Auction House, Bank (minimap tracking textures) and Mailbox (`INV_Letter_15`). Untested in game; if an icon is missing use the fallbacks in MinimapTownsfolk.lua.
- Ideas raised, not built: per-character completed-quest recorder for "did any alt do quest X" (check `/dump C_QuestLog.IsQuestFlaggedCompletedOnAccount` on Forever first - unknown if it exists).

## v0.18.0 (2026-11-19) - CraftTime (untested in game; new file in both .tocs, needs a FULL restart)
- `Features/CraftTime.lua`, option `craftTime` (/p13 > Professions > Crafting): hovering the profession window's **Create All** button adds
  "N crafts x X sec = total" to the tooltip. N = `CraftingPage:GetCraftableCount()` (fallback `numAvailable`), X = recipe spell `castTime` via `C_Spell.GetSpellInfo`.
  Hooks `ProfessionsFrame.CraftingPage.CreateAllButton` after `Blizzard_Professions` loads (ADDON_LOADED / TRADE_SKILL_SHOW). No line if no cast time is reported.
- Assumes the field names above (Blizzard retail-style frame, which Forever uses per the cooking notes). If no line appears: check script errors, `/dump ProfessionsFrame.CraftingPage.CreateAllButton`.
- Committed together with the v0.19.x work. Trad0x work from the same session is described in Trad0x\HANDOFF.md (session 11).

## What this is
Personal quality-of-life addon for **WoW Forever** (`P13Tweaks.toc`, interface 16001) and
**MoP Classic** (`P13Tweaks_Mists.toc`). Type `/p13` for the options window.

- Project folder: `C:\Users\bryan\Desktop\P13Tweaks` (git, pushed to GitHub `Parad0x13/P13Tweaks`
  `main`; everything below is committed)
- Junctioned into `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\P13Tweaks`
  (`link.ps1` makes the junctions for `_forever_` and `_classic_`)
- SavedVariables: `P13TweaksDB`. Optional dependency: **QuestieDB** (trainer locations).
- Lua errors are hidden in Forever (`scriptErrors` off in `_forever_\WTF\Config.wtf`) – use
  `/console scriptErrors 1` when testing.
- No Lua interpreter on this PC: code is only checked by reading. **Nothing from this session has been
  tested in game** except where the user reported results.
- Adding/removing a file in a `.toc` needs a **full game restart**; other changes need only `/reload`.

## v0.16.0-0.17.1 (2026-11-19) - cooking profit (built, then REMOVED) + VendorSellAll
- **Current version 0.17.1. Needs a full game restart** (.toc list changed: CookingProfit.lua removed, VendorSellAll.lua added).
- **VendorSellAll** (`Features/VendorSellAll.lua`, option `vendorSellAll`, /p13 > Towns > Vendor): with a vendor window open, Ctrl + right-click a bag item sells every other
  stack of that itemID (<= 12 stacks in total, the vendor Buyback size), 0.08 s apart, via `GLOBAL_MOUSE_DOWN` + `C_Container.UseContainerItem`; the clicked stack is sold by the
  game's own right-click. Bag/slot of the button found via GetBagID/GetBag/parent ID. UNTESTED in game (bag addons like Bagnon may not expose bag/slot).
  - **v0.31.93 fix (user report: it sold bag items when Ctrl + right-clicking a VENDOR item):** the old SlotOf climbed up to 3 parents and took ANY
    frame ID + parent ID in range as bag/slot, so merchant/action buttons were read as "bag 0, slot N". Now only `ContainerFrame%d+Item%d+` buttons or
    buttons with GetBagID/GetBag count, never anything named Merchant* or inside MerchantFrame; Ctrl ALONE (no Shift/Alt); nothing more is sold unless the
    clicked stack actually left its slot (empty or locked after 0.15 s); each queued slot is re-checked for the same itemID right before selling.
  - **v0.31.94 visual hint:** a hidden `watch` frame runs (0.05 s throttle) only between MERCHANT_SHOW and MERCHANT_CLOSED. With Ctrl alone held over a
    sellable bag item, every stack that would be sold (same `FindOtherStacks` order as SellRest, <= 12) gets an orange ADD-blend border + gold coin
    overlay (hovered one redder), and the tooltip gets "Ctrl + right-click: sell N stacks (M items) for <money>". Other stacks are located only among
    default `ContainerFrame%d+Item%d+` buttons; with a bag addon only the hovered button is marked. Releasing Ctrl clears marks and re-runs the owner's OnEnter.
  - **v0.31.95 (user: "the visual is dancing on the screen, and it doesn't work"):** the tooltip line made the tooltip jump (the game rebuilds bag
    tooltips constantly; we AddLine+Show'd after each clear) -> REMOVED; the text is now its own small backdrop label under the hovered button.
    "Doesn't work": Ctrl + right-click is a MODIFIED click, so the game most likely never sold the clicked stack, and the v0.31.93 "clicked stack
    must have left" gate then sold nothing. Now if the clicked stack is still there after 0.15 s we sell it ourselves as stack 1 (safety now rests
    on the strict SlotOf). Diagnostics in `P13TweaksDB.vendorSellLog` (last 30: click / sell / hint / "ctrl held, no hint" with the frame name).
    UNTESTED in game: if still broken, read that log from WTF.
- **VendorBuyMany** (v0.31.96, `Features/VendorBuyMany.lua`, option `vendorBuyMany`, /p13 > Towns > Vendor; .toc changed -> full game restart):
  Shift + click a vendor item goes past one stack. Read from the client (Vanilla + Mainline MerchantFrame.lua/.xml via tools/casc_named.py): the
  button's OnClick calls global `MerchantItemButton_OnModifiedClick`, which opens StackSplitFrame with maxStack = min(stack size, affordable).
  We hooksecurefunc it, raise `StackSplitFrame.maxStack` to min(affordable, vendor stock, BagRoom incl. quivers via item family) rounded to
  whole bundles, enable RightButton, and wrap the button's `SplitStack` once (`p13OrigSplit`): split > GetMerchantItemMaxStack -> BuyMany =
  stack-sized BuyMerchantItem calls 0.3 s apart (stops if vendor closes / page changes / money short); >= 150 g asks via StaticPopup
  P13TWEAKS_BUYMANY. Items with extended (token/currency) cost or refund prompt are left alone. "Cost: ... (up to N)" fontstring under the box.
  Mists client's own code NOT checked (not in the Forever CASC). UNTESTED in game.
  - **v0.31.97 (user: "doesn't go past the cap, and hard to type in - can't select numbers with the mouse"):** dropped raising
    StackSplitFrame.maxStack entirely. Now when the game opens StackSplitFrame for a vendor button (owner == btn), we Hide it and show our own
    `P13TweaksBuyManyBox` (UISpecialFrames): InputBoxTemplate numeric EditBox (real text field, mouse select, highlight on focus), Max button,
    "Cost:" / error line (bundle multiple, over max), Buy/Cancel, Enter = Buy. Hook attached at load AND on MERCHANT_SHOW (in case the global
    wasn't there yet - suspected reason v0.31.96 never raised the cap). Diagnostics in `P13TweaksDB.vendorBuyLog`. UNTESTED in game.
  - **v0.31.98 (user: Shift + left-click doesn't open the box):** log showed the hook fires and the game's box opens
    (`shift-click: index 3, game box opened true, extended cost false`) but OpenBox returned false -> MostYouCanBuy got 0. Suspect
    C_MerchantFrame.GetItemInfo on Forever (numAvailable 0 instead of -1, or no price). ItemInfo now prefers GetMerchantItemInfo (what the
    Vanilla UI uses), OpenBox never offers less than the game's own StackSplitFrame.maxStack, runs in pcall, and logs "box: ..." values.
    Also confirmed from vendorSellLog: Ctrl + right-click bulk sell WORKS with Bagnon (BagnonContainerItemN, GetBag path).
  - **v0.31.99 (user screenshot see.png: still the game's box on Mild Spices, Cooking Supplier):** saved log ended 00:54, i.e. before v0.31.98
    existed, so unclear whether .98 was tested. Now OpenBox always opens (falls back to one stack if no limit could be worked out); any
    failure prints in chat "Bulk buy box couldn't open (...)" and logs; tab/extended-cost skips are logged too. UNTESTED in game.
  - **v0.31.100 ROOT CAUSE (log: "skipped: item has a token/currency cost or refund prompt" on Hot Spices):** Forever runs the MAINLINE
    MerchantFrame, which sets `itemButton.showNonrefundablePrompt = not C_MerchantFrame.IsMerchantItemRefundable(index)` - true for nearly
    every ordinary item (Vanilla sets it to isHeirloom = false). The skip now checks only real extended cost (API extendedCost / btn.extendedCost).
    Note Forever's tabs Merchant / Buyback / Scrap - also Mainline. UNTESTED in game.
- **Cooking profit was built and then removed on request** (user moved it into TSM): v0.16.x scanned the Cooking window, listed recipes by vendor-sell minus ingredient cost, showed unlearned
  recipes with skill requirement. Findings worth keeping about THIS client (WoW Forever): it uses the MODERN profession API - no `TRADE_SKILL_UPDATE` event, no `GetNumTradeSkills`/`GetItemInfo`
  globals (use `C_Item.GetItemInfo`); recipes come from `C_TradeSkillUI.GetAllRecipeIDs/GetRecipeInfo/GetRecipeSchematic(id,false)` (`reagentSlotSchematics`, reagentType 1 = required);
  unlearned recipes are included (`info.learned == false`); `C_TooltipInfo.GetRecipeResultItem(id).lines` has "Requires Cooking (300)"; the profession frame is `ProfessionsFrame`.
  A new CreateFrame frame starts SHOWN (toggle bug). The file was deleted; saved keys cookRecipes/cookDebug/cookingProfit are cleared in Core.lua.
- Debug trick that worked: write diagnostic lines into `P13TweaksDB.<x>` then `/reload` and read `WTF/Account/*/SavedVariables/P13Tweaks.lua` (user cannot copy text out of chat).

## v0.15.0-0.15.3 – FishSession (untested in game; new file in both .tocs, needs a full restart)
- **OPEN ISSUE (handover)**: the popup did not appear on a real catch in 0.15.0/0.15.1; with 0.15.1 `/p13 fishsession debug` showed
  "slot cleared ... (not an item we saw)" (slots snapshot was empty). 0.15.2 snapshots at LOOT_READY and LOOT_OPENED and keeps a sticky
  `fishingLoot` flag until LOOT_CLOSED - NOT yet confirmed in game. Next step: user runs `/p13 fishsession debug` + a catch and reports the printed lines
  (fishing loot flag, slots in window, items remembered). If still empty, consider CHAT_MSG_LOOT as a fallback or GetLootSlotInfo link differences.
- v0.15.3: money shown as "1g 2s 33c" (coloured, zero parts dropped) and a "Per hour" line (shows "..." for the first minute).
- v0.15.1: 0.15.0 showed nothing in game, so detection now snapshots the loot slots at LOOT_OPENED (`IsFishingLoot()`) and counts a slot on LOOT_SLOT_CLEARED
  (no chat parsing). `/p13 fishsession test` shows a fake catch; `/p13 fishsession debug` prints what the events see.
- `Features/FishSession.lua`: popup on the first fishing catch:
  time since the cast that led to the catch, items caught, and worth = TSM `DBRegionSaleAvg` x count via `TSM_API` (optional dep `TradeSkillMaster`).
  Hover = item list. Closing the window (OnHide) ends the session; the next catch starts a new one. Option `fishSession` in /p13 > Professions > Fishing.
  Coin from fishing is ignored. Items with no TSM price are counted as "N without a price".

## 2026-11-17 – untested in game (all need a full restart: new file in the .toc)
- **Options window redesign** (`Options.lua`): tabbed sidebar + section headings, dark flat look.
  Tab icons are unverified on Forever (a missing one shows blank/green).
- **AggroRange** (new): target aggro gauge + chimes. Uses `ns.UnitDistanceBand` from RangeBeep
  (whose `CheckAt` now takes a unit and skips secret values).
- **MapSeamless**: dragging ~40 px past a zone map's edge hands over to the continent at the same
  zoom/spot (`CheckEdgePush`). Diagnosed from a debug log: the "stuck drag" was the zone edge.
  Unknown whether the drag continues through the map switch.
- **ProfCap**: "Mark closest Mailbox" in the portrait menu (`/p13 mail`), mailboxes from QuestieDB
  objects named "Mailbox".
- Fishing sounds question: same answer as below (SFX channel can't be split; `MuteSoundFile` offered).
- Aggro **nameplate** colouring was offered and deferred by the user ("not for now").

## 2026-11-16 (from a Trad0x session) – code committed in 885c94e
- `Features/FishKey.lua`: "Louder splash while fishing" now also sets `Sound_DialogVolume` 0 and
  turns off `Sound_EnableEmoteSounds`, `Sound_EnablePetSounds` and `Sound_EnableErrorSpeech` while
  the line is out. They're restored the same way as the others; a CVar the client lacks is skipped.
  The tooltip is updated. It passed a syntax check but hasn't been tested in game.
- Spells, footsteps and combat noise share the SFX channel with the splash, so they can't be muted
  by CVar. Offered: `MuteSoundFile` for specific sounds the user names.

## How it's built
- `Core.lua`: `ns:RegisterOption(def)`, `ns:Get/Set` (Set calls `onChange` for `key`, `numberKey` or
  `inputKey`), defaults filled on `ADDON_LOADED`, removed-option cleanup, `ns:RegisterCommand(word, help, fn)`.
- `Options.lua`: option types `toggle`, `toggleNumber`, `toggleText`, `toggleSlider`, `toggleButton`,
  `text`, `info`. Inline extras: `before`, `after`, `boxWidth`, `upper`, `maxLetters`, `snap`,
  `min/max/step/format/sliderWidth`, `buttonText/buttonWidth/onClick`.
  The window has a sidebar of tabs (Map, Combat, Quests, Towns, Professions, Chat & keys), each with
  section headings. **A new option must be added to `LAYOUT` at the top of Options.lua** (tab, section);
  one that isn't listed still shows, in an "Other" tab. Last tab opened is saved as `optionsTab`.
- `Features/*.lua`: one feature per file, each registers its own options and commands.

## Features (load order in the .toc)
| File | What it does | Commands |
|---|---|---|
| MapCircle | ring shrinks onto you when the map opens | |
| MapSeamless | one seamless zoomable world map (continent ↔ zone handover) | |
| MapTerrain (+ MapTerrainData) | draws the game's minimap terrain tiles over Kalimdor / Eastern Kingdoms continent and zone maps (only tiles in view; textures on a frame inside `ScrollContainer.Child`, under the pins). Tile col = `32 - worldY/533.33`, row = `32 - worldX/533.33`; map corners from `C_Map.GetWorldPosFromMapPos(map, (0,0)/(1,1))`. **Forever can't load them by path, only by file ID** (tested 2026-11-16 with a `/p13 tiletest`, since removed) – IDs in `MapTerrainData.lua`, generated from the community listfile (`world/minimaps/{azeroth,kalimdor,2991}/mapCC_RR.blp`, key `col*64+row`, keyed by instance ID). **Zephras Isle** (Forever starter island, uiMap 2521/2665) is its own world, instance 2991 – its 72 tiles are in the listfile under folder `2991`. `/p13 mapinfo <name>` (kept for now) logs a map's instance + world bounds to `P13TweaksDB.mapInfoLog` – use it to add other Forever zones (Riverglades not checked yet). Hides `MapExplorationPinTemplate` overlays while on. Zone-name labels on continent maps. Options `mapTerrain` (+ opacity `mapTerrainAlpha`), `mapTerrainLabels`, `mapTerrainButton` (Terrain/Painted toggle button bottom-left of the map, shown only on maps with terrain). **Cave view** (option `mapCaveView`, button order 15): when the map is open on your own zone, `IsIndoors()` and the game has no separate map for the spot, the real `Minimap` is reparented into the `ScrollContainer`, sized to the picture's short side, zoom 0, over a dark backing frame; mouse wheel on the minimap (own `OnMouseWheel`, original script put back) zooms it. Its regions and NAMED child frames (compass ring, border, buttons) go alpha 0 meanwhile; unnamed children (addon pins) stay. Our own gold player arrow at its centre (the minimap's arrow doesn't come along), rotated by `GetPlayerFacing()` unless `rotateMinimap`. **Don't change the minimap mask**: an earlier version made it square and "restored" `Textures\\MinimapMask`, which broke the minimap on Forever – there's no getter for the original. Restored on map hide / going outside (parent, points, size, scale, strata, level, zoom, wheel, alphas). **No panning** – tried (bigger minimap in a `SetClipsChildren` frame, slid by dragging) and removed: the game doesn't clip the minimap, it spilled over the screen. Wheel = engine zoom steps, via an invisible wheel-catcher frame over the minimap. Button toggles for the current indoor visit. Buildings count as indoors too. Also MapMemory now skips its restore when the best map is a cave/dungeon map (type > Zone) | |
| MapMemory | map reopens where you left it | |
| MapMiddleClick + MapCenterKey | middle-click the map or its **Center** button (option `mapCenterButton`): centre on yourself and zoom in to ~800 yards across. Map buttons sit in a bottom-left row laid out by `ns:AddMapButton(button, order)` in Core.lua (terrain toggle 10, Center 20) | |
| InteractIcons | floating interact icons on nearby objects (soft-target CVars) | |
| RangeBeep | beep when target is **X yards** (typed; snapped to the nearest checkable range). Exports `ns.UnitDistanceBand(unit, maxYd)` | `range`, `dot` |
| AggroRange | gauge for a hostile, not-yet-fighting target: estimated aggro radius (20 yd ± 1 per level difference, 5–45) red, 5 yd warning yellow, your distance band white; chime near the edge, double chime inside. Draggable (`aggroRangePos`) | `aggro` |
| ProfCap | notice when a profession is at/near its cap; click a row = waypoint to nearest trainer; **right-click your own portrait → "Mark closest Class Trainer" / "Vendor (to sell)" / "Mailbox" (QuestieDB objects named "Mailbox", key `MAILBOX`, any faction) (nearest NPC with the vendor flag, key `VENDOR`; replaced "Repair (anvil)", which replaced "General Goods" – both still `/p13 repair` / `/p13 goods`) / "Auction House" (nearest auctioneer, key `AUCTION`) / "Weapon Master" (submenu per weapon; hardcoded `WEAPON_TEACHERS` by NPC name; pre-Cata clients only) / one "Mark closest <Profession> Trainer" per profession (icon, rank-aware via `GuideTo(p)`, list rebuilt each time the menu opens; only professions in `PROF_WORDS`)** | `prof [name\|reset]`, `trainer`, `goods`, `repair`, `sell`, `mail`, `ah`, `weapon [weapon]` |
| MinimapTownsfolk | bank / auction house / anvil (repair) icons on the minimap. Uses the game's own tracking (`MINIMAP_TRACKING_BANKER/AUCTIONEER/REPAIR`) when it exists (MoP); otherwise own pins via Questie's HereBeDragons-Pins, NPCs from ProfCap's QuestieDB scan (`ns.GetTownNpcs("BANK"/"AUCTION"/"REPAIR")`, matched on `LibQuestieDB.Enum.npcFlags` or title). Option `minimapTownsfolk`; `worldmapTownsfolk` = same icons on the world map, now drawn on our own layer in `ScrollContainer.Child` (like FlightPoints; no HBD – the HBD world pins weren't showing for the user), on zone/city maps only (each icon converted through world coords to whatever zone map is open, cached per map). World map needs only QuestieDB; own minimap pins still need Questie's HBD. Pin frames pooled. Errors reported in chat (pcall) | `townsfolk` (rebuild + counts) |
| FlightPoints | every flight point (own faction + neutral) on the world map, drawn on its own layer in `ScrollContainer.Child` (no Questie/HBD needed; positions converted through world coords so they show on the continent and its zone maps): white + green tick = unlocked, red + red cross = not unlocked, grey + ? = unknown (ready-check textures as badges, dark disc behind each icon). Positions from `C_TaxiMap.GetTaxiNodesForMap(continent)` (fallback: QuestieDB `FLIGHT` flight masters, no status). Known state learned on `TAXIMAP_OPENED` (`TaxiNodeGetType` CURRENT/REACHABLE) into `P13TweaksDB.knownFlights[char] = {names, continents}`; a continent counts as checked once its taxi map was seen. **On Forever only CURRENT/REACHABLE are yours; DISTANT = not unlocked** (verified from a log: a level-11 char's Everlook etc. are DISTANT with hidden buttons). Each taxi visit sets every listed node known/unknown, so stale entries self-correct. Option `flightPoints`. **Flight master's map** (classic `TaxiFrame`, option `flightPointsTaxi`): the taxi map lists every node of the continent; non-CURRENT/REACHABLE ones in our faction-filtered C_TaxiMap list get red-cross icons (name tooltip, not clickable) at `TaxiNodePosition` measured from the **top-left** of `TaxiRouteMap` (matches the game's `TaxiButton<i>` centres exactly). Druid-only "Nighthaven, Moonglade" isn't on the taxi map | `flights` |
| MapRoute | **double-click** the world map (two left mouse-downs ≤0.4 s, ≤12 px apart; uses the FIRST click's map + spot, since a continent click opens the zone) → route: straight walk vs walk → unlocked flight master → fly → walk (cost: distance / speed; speed = mount speed seen while `IsMounted()` per char in `P13TweaksDB.routeMountSpeed`, else 7 yd/s; flight 30 yd/s × 1.25 detour + 25 s). Flights from `C_TaxiMap.GetTaxiNodesForMap(continent)` filtered by `ns.IsFlightKnown` (FlightPoints), all assumed connected. Drawn with `CreateLine` on a layer in `ScrollContainer.Child` (dashed yellow walk, solid blue fly, raid-star destination); world↔map via each map's `GetWorldPosFromMapPos` corners. Game waypoint + supertrack on the next stop; re-plans on landing (`UnitOnTaxi` false) / `PLAYER_CONTROL_GAINED` / new zone; clears within 25 yd. "Clear route" map button (order 25). Option `mapRoute` | `route [clear]` |
| FishKey | one key (default `` ` ``) casts Fishing, then becomes Interact to reel in; optional louder splash with SFX % slider | `fish` |
| KillsToLevel | "N more" popup under the character after an XP kill + per-mob kill tally line; kill counts window with per-mob / all clear | `kills`, `killtest`, `killmove` |
| ChatFade | chat hidden until hovered; optional: show for N seconds when a message arrives | `chat` |
| ChatScroll | one wheel notch = one line; Shift = top/bottom, Ctrl = page | |
| SpellReady | chime when a typed spell (default "Skysight", comma list, item names too) comes off cooldown. On cooldown events it sets a `C_Timer` for the ready moment; GCD (≤1.5 s) ignored; only chimes after it has seen the spell cooling. Sound: auction house bell ding (`SOUNDKIT.AUCTION_WINDOW_OPEN`). Option `spellReady` + `spellReadyNames` | `ready` |
| QuestShare | teammates' quests + objective progress, only for group members who also run P13Tweaks (the game exposes no one else's quest log). Addon messages, prefix `P13Q`, on PARTY/RAID/INSTANCE_CHAT: `H^proto` hello (answered with a full list), `C` clear, `Q^id^state^title^+obj~-obj`, `R^id`, `X` sharing off. Own token-bucket send queue (8 burst, 1/1.1 s). Deltas from `QUEST_LOG_UPDATE` (1 s debounce); quests hidden under collapsed headers are kept, not removed. Window ("Ask again" re-sends hello) + tooltip line "Name: 3/10" when an objective text contains the hovered mob/item name. Options `questShare` (+ View), `questShareTooltips` | `quests`, `questsdemo` (pretend teammate = your own log, for testing solo) |
| FreeKeys | keys with nothing bound (`GetBindingAction(mod .. key, true)` empty) over a fixed list (main keyboard, F1-12, nav, numpad, mouse 3-5, wheel) × no modifier / Shift / Ctrl / Alt. Options window: info line with the free plain keys. (Asked while looking for a key for Scrap's "Toggle Item Under Mouse" binding – Scrap already has that.) | `freekeys` |
| QuestMobArrow | draggable on-screen arrow (`Media/Arrow.tga`, rotated `atan2(dY,dX) - GetPlayerFacing()`, green ahead → red behind; fake 3D: texture box is 64×32 so `SetRotation` draws it foreshortened like a shape on the ground – ahead points up the screen, behind points down; ring + shadow under it, up to 30 % smaller when behind; direction word "ahead / ahead, left / to your right / behind you" in the label) to the nearest **spawn point** of a creature still needed: each unfinished quest-log objective text is matched by name against QuestieDB `Quest.Get(id,"objectives")` groups [1] creatures, [5] kill credit, [3] items → `Item.Get(id,"npcDrops")`. Spawns via `Npc.Get(id,"spawns")` + ProfCap's `ns.LoadAreaMap`, cached as world points. Re-scan on `QUEST_LOG_UPDATE` (1 s debounce), nearest every 0.5 s (keeps the old spot unless the new one is 15 % / 10 yd closer – stops flip-flopping), arrow redrawn every frame with its angle eased toward the real one (`EASE` 18/s) for smooth turning; "around here" within 15 yd; arrow hidden when facing is unavailable. Needs QuestieDB. Option `questMobArrow`; position `questMobArrowPos`. First version – user will iterate | `mobarrow` (list targets + nearest) |

## Sharing with another PC
**v0.35.42: the friend now uses `install.bat`, NO Git** (replaces everything below for her; link.bat stays for the dev PC).
She downloads the ZIP from GitHub once (Code > Download ZIP), extracts, double-clicks install.bat; re-running the same
file is the update. The repo is public: it `curl`s `codeload.github.com/Parad0x13/P13Tweaks/zip/refs/heads/main` into
`%TEMP%\P13Tweaks_install`, `tar -xf` (both built into Win10/11), and `robocopy /MIR` the extracted folder into
`_forever_\Interface\AddOns\P13Tweaks` (a real copy; excludes `.git tools *.bat *.md .git*`; /MIR deletes stale files).
GitHub unreachable -> installs the files next to install.bat instead (yellow banner). WoW found like link.bat (dragged
folder first, then registry, then usual folders). An old Git-era junction at AddOns\P13Tweaks is removed with plain
`rd` (only the link, never its target) and replaced by the copy. In a folder with `.git` (dev PC) it does nothing.
Banner: green `color 2F` = latest installed, yellow `E0` = could not check, red `4F` = not installed + reason.
Then: full restart when robocopy /L reports a "New File" (incl. first install, deleted files) or the .toc differs
ignoring its `## Version:` line; `/reload` for changed files only; nothing if nothing changed. Wow.exe via tasklist.
Tested against a fake WoW folder (passed as %1): fresh, re-run, older version, edited file, deleted file, old junction,
offline with and without files, dev-folder guard.
Git clone + junction only (no copy-based installer; it was removed in v0.3.6). Partner: install git, clone the repo
(private: sign in / read-only token), double-click `link.bat` once. Updating = `git pull` + full WoW restart.
**v0.31.11: `link.bat` is the only link script** (link.ps1, `Link P13Tweaks.bat` and `Update P13Tweaks.bat` removed;
her PC can't run PowerShell scripts). Pure cmd + `mklink /J`, CRLF via `.gitattributes`. **WoW Forever (`_forever_`)
only** - the existing `_classic_` junction on the dev PC is left as it is; re-make it by hand (`mklink /J`) if it's ever lost.
Finds WoW via registry + usual folders on every drive, or a folder dragged onto it / pasted when not found.
Reports what was at `AddOns\P13Tweaks` (link here = all good / link elsewhere / PLAIN FOLDER = something replaced the
link / nothing) and repairs it. Also deletes the old copy-installer leftovers (Startup "P13Tweaks updater.lnk",
desktop "Update P13Tweaks.lnk", `%LOCALAPPDATA%\P13Tweaks\`).
Open issue (2026-11-25): on her PC the link "goes away" after a WoW restart, so pulls don't reach the game. Cause
unknown - ask her to run link.bat again after it happens and report what it says it found.
Same day: she found `AddOns\P13Tweaks` via Windows search and deleted its contents - through the junction that deletes
the real clone (only `.git` survived). Recovered with `git fetch origin` + `git reset --hard origin/main` in the clone.
Told her: never delete/copy inside AddOns\P13Tweaks; work only in the project folder; run link.bat once (WoW closed).

## Session 2026-11-17 (v0.2.0 to v0.3.2; the quest-log button was tried and replaced by a footer button in /p13) – untested in game, not yet committed
- **Versioning**: `## Version:` in BOTH .toc files is bumped on every update (user's request, so they and their
  friend can confirm matching builds). `ns.version` (Core.lua) reads it. Shown in the options title, in the quest
  window ("Versions:" line, red when different), via `/p13 version`, and exchanged in `H^proto^ver` / `C^ver`
  (old clients ignore the extra field); a one-time chat line appears when a teammate's version differs.
- **QuestShare**: window now has two views (button toggles, saved as `questShareView`): *By quest* (union of everyone's
  quests, each player's status: progress counts / ready / failed / "already completed" / "not started") and the old
  *By player*. New message `D^id` = "I finished that quest" (sent only for quest ids someone in the group has had, so
  "not started" vs "done" can be told apart). Clicking one of your quests, or "Share all", pushes it to the group with
  the game's own `QuestLogPushQuest` (2 s apart). New option `questShareAuto` (default off): `AcceptQuest()` on
  `QUEST_DETAIL` when the "npc" is a group member. Players without P13Tweaks are listed as "can't be shown".

## Session (2026-11-16, late) – committed at "handover"
Status per item: what the user reported in game. Everything else here is untested.
- **Flight master's map**: not-unlocked flight points as red-cross icons – **confirmed right**.
- **Zephras Isle terrain** (own world, instance 2991; tiles from the listfile) – added, not commented on.
- **MapRoute** (new): double-click route (walk / fly via unlocked flight points), star + dashed/blue lines,
  game waypoint + arrow, re-plan on landing. User fixes: removing the pin clears the route; the game's pin is
  hidden on the world map while ours is active (star only); double-click the star removes it.
  `C_Map.GetUserWaypoint().position:GetXY()` errors on Forever – read `.x`/`.y`.
- **MapOverlay** (new): see-through, click-through, follows you, chrome hidden, picture centred and scaled to
  fill the screen, 20 % opacity – user: "perfect" for chrome hiding; flicker fixed (game's `mapFade`).
- **Cave view** (in MapTerrain): borrowed minimap in the map window indoors – works; arrow + wheel zoom added;
  compass ring/+− buttons hidden; **mask must not be changed** (broke the minimap); panning tried and removed.
- **MapMemory**: no restore when the best map is a cave/dungeon map.
- **MinimapTownsfolk**: world map icons now on our own layer (HBD world pins weren't showing); no login nag.
- **ProfCap portrait menu**: "General Goods" → "Repair (anvil)" → now **"Vendor (to sell)"** (`VENDOR` key by
  NPC flag); `/p13 repair`, `/p13 sell`, `/p13 goods`.
- **QuestMobArrow** (new): arrow to the nearest spawn of a creature still needed for a quest – user: "nice";
  fake 3D (flattened), smoothed turning + no flip-flopping added after "jittery".
- **FreeKeys** (new): `/p13 freekeys` + info line in options (for binding Scrap's toggle; Scrap already
  has "Toggle Item Under Mouse").
- `/p13 mapinfo <name>` (MapTerrain) kept as a tool for adding other Forever maps' terrain.
- **Fishing map**: built and removed (see below). Riverglades terrain: check later (open item 7).

## Earlier this evening – terrain map
User-tested in game unless noted:
- **MapTerrain** (new): real minimap terrain on the world map – "looks pretty good". Button
  row bottom-left (Painted/Terrain toggle + Center). Path loading failed, file-ID loading works.
- **Center button** + middle-click now centre **and zoom in** (~800 yd view). Zoom feel not commented on yet.
- **FlightPoints** no longer needs Questie (own layer); badges (tick/cross/?) added. Bugs fixed: icons
  had no parent (local `pinLayer` declared after `GetPin` → nil global) so they were placed 1.25× off;
  `pos and pos:GetXY()` only kept x. Retired `zzOLD…` nodes filtered (one sits on Ratchet).
  **Last fix not yet confirmed in game.** After the commit: not-unlocked flight points on the flight
  master's map (first try mis-placed them – fixed from a debug log; **confirmed right in game**); MinimapTownsfolk no longer warns
  at login when Questie is off (only on option change / `/p13 townsfolk`) – **untested, uncommitted**.
- **MapSeamless**: zoom options' instant rebuild crashed on a fresh character (used WorldMapFrame's map
  instead of `sc.mapID`). **SpellReady**: secret cooldown values handled (item 6 below).
- Gotchas learned: Lua `a and f()` truncates multi-returns; a local must be declared above every function
  that uses it; read SavedVariables to get in-game debug output (user can't copy chat) – write a log
  table into `P13TweaksDB`, user `/reload`s, read `_forever_\WTF\Account\*\SavedVariables\P13Tweaks.lua`.
- **Removed (user: "does little to nothing")**: a fishing map (Fishing button, zone skill labels, find-fish box,
  catch learning) was built and deleted the same session, never committed. Its research is worth knowing: every
  WoW Forever fishing guide gives the Classic Era zone values unchanged (clean = min + 95), reported not confirmed;
  skill-ups come only from successful catches; Zephras Isle 1/25. Saved keys `fishMap`, `fishMapView`, `fishLog`
  are cleared in Core.
- Ideas not done: low-res overview images if fully-zoomed-out continent hitches; MinimapTownsfolk and trainer
  lookups still need Questie/QuestieDB (most alts have Questie disabled).

## Previous session (2026-11-16)
- **QuestShare** (new, multiplayer): see the table row above. Untested in game; `/p13 questsdemo` tests it solo.
- **SpellReady** (new): spell-ready chime (was uncommitted from the previous session).
- **ProfCap trainer titles**: Forever's Zephras Isle Fishing trainer Baelann Swiftcurrent is titled `<Fisher>`
  (Valanaar, 63.3 75.7) and was missed; fishing words are now `fishing`/`fisher`. Also First Aid
  `medic`/`physician`/`surgeon` and Leatherworking `leathercraft`. Found by decoding QuestieDB's baked
  data: `QuestieDB_Forever.toc` lines `## X-Npc-<id>-<field>: <base64 CBOR>` (field `S` = map of the
  string/number fields by key index: 1 name, 13 friendlyToFaction, 14 subName, 15 npcFlags; field `7` = spawns).
- (installer/ was removed later; see "Sharing with another PC".)

## Earlier session's changes
- **RangeBeep**: "beep when target is X yards" with a typed number (default 30); ranges from the
  LibRangeCheck item list, 28 yd via follow range.
- **ProfCap** (new): cap notice, trainer waypoints from QuestieDB (`C_Map.SetUserWaypoint` + supertrack),
  rank-aware (Journeyman…Grand Master by current cap). Class trainer entry added via
  `Menu.ModifyMenu("MENU_UNIT_SELF", …)` (option `classTrainerMenu`, default on).
- **ChatFade**: new messages in the selected tab bring chat back (`chatFadeShowNew`, `chatFadeShowSecs`=5).
- **FishKey** (new): override bindings (`SetOverrideBindingClick` → secure macro button, then
  `INTERACTTARGET`), `SoftTargetInteract` temporarily 3; swaps back 0.5 s after the channel ends.
  Louder splash sets SFX volume to the slider %, mutes music/ambience, sound in background; original
  values kept in `P13TweaksDB.fishSavedSound` and restored 3 s after fishing / at next login.
  Master volume is deliberately **not** touched (user asked for that change to be reverted).
- **KillsToLevel**: running kill tally (`P13TweaksDB.killCounts["Name-Realm"] = {total, mobs}`), shown as
  "Mob ×N" under the "N more" text; total only in the window. Popup lasts ~4 s (2.4 shown + 1.6 fade).
  Bug fixed: option key `killTally` used to collide with the data table.
- **Removed**: Quest target key (`PriorityTarget.lua` and `Bindings.xml` deleted, toc lines removed,
  saved keys cleaned in Core). Needs a game restart.

## Open items / ideas offered, not done
1. Trainer matching uses English NPC titles from QuestieDB – unverified in game, English client only.
2. Class trainer: titles assumed "<Class> Trainer"; first lookup in a session scans all NPCs (brief hitch).
3. Fishing bite detection isn't possible for addons; louder splash is the workaround.
4. Offered: filter which chat messages bring chat back; a "line out" timer; show the game's own kill
   statistic (`GetStatistic`, only if Forever has achievements) in the kill window.
5. **TODO (user asked, later):** center the map on a teammate – e.g. the Center button (or a second
   button next to it) cycles through you and each party/raid member wherever they are
   (`C_Map.GetBestMapForUnit("party1")` etc., then the same pan + zoom as `CentreOnPlayer(true)`).
7. **Later:** check Riverglades' terrain once the user has been there. It's uiMap 2548 on Eastern
   Kingdoms (world 0, X -6467..-9700, Y -1892..-6742 → tiles cols 35-44, rows 44-50). All those tiles have
   listfile IDs, some very recent (>5,000,000), which may be retail pictures rather than Forever's.
   If it looks wrong in game, Forever uses its own tiles there and they need different IDs.
6. WoW Forever has "secret" values (e.g. spell cooldowns in combat; `issecretvalue`): addon code
   can't compare them. SpellReady now retries every second instead of erroring; watch for this
   elsewhere.

## Git
Everything committed and pushed at the end of the 2026-11-16 late session (routes, overlay, cave view,
quest enemy arrow, free keys, Zephras terrain, flight master map icons). Commit/push on "close"/"handover"; end messages with
`Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

- **v0.3.x additions**: `Features/MinimapButton.lua` (round "P13" minimap button; left = options, right = `/p13 quests`,
  draggable, angle in `minimapButtonAngle`, option `minimapButton`). The /p13 window footer has a "Teammates' quests"
  button (calls `ns.commands.quests`). The quest-log "Teammates" button and its option were removed in 0.3.2.
- **installer/Link-P13Tweaks.ps1 + `Link P13Tweaks (git).bat`** (new): git-based setup so `git pull` updates the game.
  Installs git via winget if missing, clones to `%USERPROFILE%\P13Tweaks` (token from `$Token` or the older installer's
  copy; remote URL carries it), replaces the copied `AddOns\P13Tweaks` folder with a junction to the clone, and makes an
  "Update P13Tweaks" desktop shortcut that re-runs it (pull). Parse-checked only, not run. The old Update-P13Tweaks
  startup updater skips junctions, so it's harmless alongside.
- **v0.3.3**: each player's name shows their P13Tweaks version (`VerTag`, red when it differs from yours) in both quest views.
  "Ask again" now sends the hello, waits 6 s, and reports per group member: updated (N quests, version) / no answer /
  no P13Tweaks - in chat and as a "Last check" block at the top of the window. Members get a `heard` timestamp on any message.
- **v0.3.4**: by-quest view no longer lists a "You" row (or the old "Versions:" line) - only teammates; your own
  quests still appear as clickable titles. Link-P13Tweaks.ps1: fixed a bug where re-running it (desktop shortcut)
  threw "Failed" after pulling because it copied itself onto itself; the shortcut now runs the script from the clone
  (`%USERPROFILE%\P13Tweaks\installer\Link-P13Tweaks.ps1`) so pulls update it, and it logs the .toc version it finds.
- **v0.3.5**: `link.ps1` is now THE way to link a clone (auto-finds WoW on any drive, replaces a plain copied
  AddOns\P13Tweaks with the junction, idempotent, `-NoPause` for terminals). Removed the git-installer
  (`Link-P13Tweaks.ps1` + `.bat`) from v0.3.2-0.3.4. Partner setup is now: install git, `git clone` the repo, run link.ps1,
  then just `git pull` (+ full WoW restart to see a new .toc version). The older copy-based installer remains.
- **v0.3.7**: the version now lives in `Version.lua` (`ns.version`, loaded first in both .tocs) as well as `## Version:` in the
  .tocs - bump all three every update. Reason: `/reload` re-reads Lua but NOT the .toc, so a pull + `/reload` now shows the
  new version. Only adding a new file to the .toc (or changing Interface/SavedVariables) still needs a full game restart.
  Partner setup = clone on her Desktop + `link.ps1` once; afterwards `git pull` + `/reload`.
- **v0.4.0**: third quest-window view "side by side" (View button cycles by quest -> side by side -> by player; `questShareView`
  = quest/compare/player). One column per player (you first, version under each name), one row per quest, cell = count
  ("3/10", single objective) or percent, ready/done/failed/"-" (not started); furthest along = green, behind = amber; a
  "gap" column = max-min progress in %, rows where players differ sort first; "Show: diffs/all" button (`questShareDiffOnly`).
  The window widens to fit (`W` is now variable, `CMP_*` constants). Rows carry `.cells/.titleW/.nowrap`. Untested in game.
- **v0.4.1**: `/p13 questsdemo` now adds TWO pretend teammates (Demo Ann, Demo Bob) built from your own quest log with
  built-in differences (behind / quarter way / ready / not started / already done / two fake quests only they have / Bob on
  version 0.3.9), so the side-by-side view, gap column and version tags can be tried alone. Run it again to remove them.
- **v0.5.0 QuestWhere** (new file `Features/QuestWhere.lua`, in both .tocs - NEEDS A FULL GAME RESTART once): click a quest you
  don't have in the teammates' quests window (any of the 3 views) -> panel "How do I get this quest?": blockers (level, race/class
  bitmasks via `bit`, `exclusiveTo`, `parentQuest`, `requiredMinRep`), tree of `preQuestGroup` (all) / `preQuestSingle` (any one)
  with done / in your log / not done (depth <= 6), the next quest to start (`NextStep`), its givers from `startedBy`
  ({creatures},{objects},{items}) with nearest spawn (spawns {area={{x,y}}} + `ns.LoadAreaMap`), and a waypoint button.
  QuestieDB field names are in `QuestieDB/src/meta/questMeta.lua` (`[2]='startedBy'`, `[12]='preQuestGroup'`, ...). Exports from
  QuestShare: `ns.QuestCompleted`, `ns.HasQuest`; window rows carry `.guide = questId`. Option `questHow`; command `/p13 questhow <id>`.
  Untested in game; the pretend teammates' fake quests (9990001/2) have no QuestieDB record by design.
- **v0.5.1**: fixed "tap twice after /reload": `BuildWindow` left the new quests window shown, so the first `ToggleWindow`
  hid it. It now `Hide()`s at the end of the build (callers show it).
- **v0.5.2**: opening the quests window re-syncs with the group: `OnShow` sends the hello (teammates resend their lists)
  and schedules `SendFull` for mine, quietly, at most once per 10 s, only when sharing is on and you're grouped.
- **v0.5.3**: opening the quests window from the /p13 menu (footer "Teammates' quests" button and the "View" button next to
  "Share quests with my group") closes the /p13 window, only when the quests window actually opened.
- **v0.5.4**: "You" is never shown in the quests window: the side-by-side view no longer has a "You" column (teammates only; your
  own quests still make rows so you can see where everyone else is on them; colours/gap are among teammates).
- **v0.6.0**: fourth quests-window view "sync plan" (View button cycles quest -> side by side -> sync plan -> player;
  `questShareView` = quest/compare/plan/player). `BuildPlan`: sections "Share these" (you hold it, a teammate lacks it;
  click = `PushQuest`), "Get these" (only teammates hold it; click = QuestWhere panel), "Ask a teammate to share" (a teammate holds
  it, another lacks it, you don't hold it), "Catch up" (2+ holders at different progress, via `CompareCell` scores). Players who
  finished a quest count as neither holders nor lackers. "You" is only ever written lowercase inside sentences, never as a label.
- **v0.6.1**: the sync plan no longer suggests sharing a quest a teammate can't accept. New message `P^level^race^class^numQuests`
  (sent after `C` in `SendFull`, on level-up, and when my quest count changes); members get `.level/.race/.class/.numQuests`.
  `WhyNot(m, name, id)` (QuestShare) uses `ns.WhyCantTake(id, who)` (QuestWhere `Blockers(lib,id,who)`, now parametrised for
  a teammate: level, max level, race/class bitmask, exclusiveTo, parentQuest, preQuestGroup/Single) plus "quest log full".
  Teammates who can't take it go under "Can't be shared yet" with the reasons; "Share all" skips them too. Prerequisite /
  exclusive quest ids are tracked (`Track` + `ns.QuestRelated`) so everyone reports (D) whether they've finished them.
  Only applies to teammates on 0.6.1+ (they send P); older ones are assumed able. Range (they must be close) isn't checked.
- **v0.6.2**: teammate data now lands all at once. New message `E` (end of a full list; `SendFull` = C, P, all Q, D, E). On `C`
  the receiver collects that teammate's list in `incoming[who]` (live `members[who]` untouched, window shows the old data plus
  "Syncing with teammates..."); on `E` it marks complete, and when every list in progress is complete (`TryApply`) or after
  `SYNC_TIMEOUT` (12 s, for clients without `E`) all are swapped in together (`ApplyIncoming`) and the window refreshes once.
  Single deltas (Q/R/D/P outside a full list) still apply immediately. No protocol bump: old clients ignore `E`.
- **v0.6.3**: "Syncing with teammates..." now shows from the moment a resync is asked for (window opens, "Ask again", someone joins:
  `StartSync()` = 8 s window, `IsSyncing()`) until the lists land (`ApplyIncoming` clears it), not only after the first `C`
  arrives. The sync plan no longer says "Everyone is on the same quests" while syncing.
- **v0.6.4**: sync plan "Catch up": the quest is one line, then one indented line per player ("Ann 3/10 (behind)", "Bob 10/10 (ahead)")
  via `e.sub` in `Section`.
- **v0.6.5**: sync plan uses your own character name (class colour) instead of the word "you" (`myLabel`; `NameColor("player")`).
- **v0.6.6**: sync plan "Can't be shared yet": one line per quest, then one indented line per player with their reasons
  (your own name first when it's you), instead of repeating the quest on every line. Clicking the quest opens the how-to panel when you're the one blocked.
- **v0.7.0 MapDraw** (new file `Features/MapDraw.lua`, in both .tocs - needs a FULL GAME RESTART once): "Draw" button in the map button row
  (order 30; Undo 31 / Clear mine 32 appear while drawing). Draw mode puts a mouse `catcher` frame over `ScrollContainer`
  (level +90, right-click passes through via `SetPassThroughButtons` if present); left-drag samples `sc:GetNormalizedCursorPosition()`
  (0..1 map coords) every >= 0.005 apart, max 300 points. Lines are drawn in a layer under `sc.Child` exactly like MapRoute (scaled 1/canvasScale,
  pooled `CreateLine`s, redrawn when `version`/map/scale changes). Sharing: prefix `P13M`, `S^map^id^part^parts^RRGGBB^points` (points = 4 chars each,
  two 12-bit base-64 numbers; 50 points per message; own token bucket 4 burst, 1 per 1.5 s), `U^id` undo, `X` clear. Strokes carry the sender's class colour.
  Newcomers get my strokes resent (3 s after the roster changes); lines of people who leave are dropped. Options `mapDraw`, `mapDrawFade` (+ `mapDrawFadeMinutes`, default 5; fade itself off by default since v0.19.5;
  last 30 s fade out). `/p13 mapdraw clear | demo` (demo = two pretend teammates' sine-wave lines on the open map). Untested in game.
  Note: normally LEFT-drag pans the map; while drawing it draws instead.
- **v0.7.1**: sync plan "Can't be shared yet": under each blocked player's line, a clickable "-> find: <quest>" line for every quest they'd have to
  finish first (prerequisites, the parent quest). `Blockers()` (QuestWhere) now returns `reasons, refs`; `ns.WhyCantTake` and `WhyNot` pass `refs` on;
  `ns.QuestName(id)` added. Clicking opens `ns.ShowQuestGuide(id, title, { forName = "Ann" })` = where that quest starts + waypoint, whatever
  your own progress on it is ("you've finished it yourself" / "it's in your log" are noted). Plan sub-lines may now be tables `{text, indent, guide, who}`.
- **v0.7.2**: map drawing - "Undo" and "Clear mine" now show whenever you have lines on the map (not only in draw mode):
  `UpdateButtons()` (called from `Changed()`); they hide again when your lines are gone/faded. `/p13 mapdraw clear all` also clears
  teammates' lines from your own map (and sends the clear for yours).
- **v0.7.3**: map drawing lines were visible only in the black border outside the map picture on the friend's PC (hidden behind the map's own
  layers). The draw layer is now `sc.Child` level + 25 (was +16; route +18, flight points +20). If lines are STILL hidden, parent the layer to the
  ScrollContainer / WorldMapFrame instead of `sc.Child` and convert coordinates (canvas scale + scroll) by hand.
- **v0.7.4**: map drawing lines still hidden on the game's PAINTED map (visible on the terrain map, where exploration pins are hidden). The draw layer
  is now raised dynamically (`RaiseLayer`): at most once a second it scans `sc.Child:GetChildren()` and sets the layer's strata to the highest found and
  its level to highest+1 (cap 9999). `/p13 mapdraw debug` prints the layer's level/strata, the canvas' child count / highest level / strata and how many
  lines were drawn - paste that if lines are still hidden (the next idea would be a host frame outside `sc.Child`).
- **v0.7.5**: hold Shift + left-drag draws on the map without pressing the Draw button. `MODIFIER_STATE_CHANGED` sets `shiftHeld`; `RefreshCatcher()`
  shows/enables the mouse catcher while `drawing or shiftHeld or a stroke is in progress`, so left-down goes to the catcher (no panning). The Draw button
  remains as the "sticky" mode. Shift+click on blank map has no default function that I know of (on pins it links/tracks), nothing in this addon uses it.
- **v0.7.6**: removed the map "Draw" button (hold Shift + left-drag is the only way to draw; Undo / Clear mine still appear while you have lines).
  Clicking one of your quests in the teammates' quests window now selects it in the game's own quest log (`SelectInGame`: `SelectQuestLogEntry` +
  `QuestLogFrame` on classic-style logs, `C_QuestLog.SetSelectedQuest` + `QuestMapFrame_OpenToQuestDetails` on map-based ones, plus
  `C_SuperTrack.SetSuperTrackedQuestID`); Shift-click shares it with the group instead (the "Share these" plan lines still share on a plain click).
  Quests of mine in the by-player view and the catch-up lines are clickable too. Untested in game.
- **v0.7.7**: removed the map "Center" button and its option `mapCenterButton` (middle-click centres; `ns.CentreMapOnPlayer` stays in MapCenterKey.lua for
  middle-click and the overlay). Saved keys `mapCenterButton`/`mapCenterKey` are cleared in Core.
- **v0.7.8**: bug - a teammate on an OLDER P13Tweaks (no `E` end-of-list marker, maybe no version) showed as "no P13Tweaks": their list sat in
  `incoming` until the 12 s timeout, but "Ask again" reported after 6 s. Fix: `CheckQuiet` marks a list complete after 3 s with no new message
  (`incoming[who].last`), "Ask again" now reports after 9 s, and its wording no longer claims "no P13Tweaks" (older versions without a version number are
  reported as updated + "older P13Tweaks"). A version from before quest sharing existed (or sharing off) is indistinguishable from no addon.
- **v0.8.0**: removed the map Overlay feature entirely (`Features/MapOverlay.lua` deleted, .toc entries, option `mapOverlay`/`mapOverlayAlpha`, the HANDOFF
  table row). Core clears its saved keys and, if a /reload had left the game's `mapFade` CVar switched off, restores it from `mapOverlaySavedFade`.
  `ns.CentreMapOnPlayer` stays for middle-click. The .toc lost a file: a full game restart is needed after pulling.
- **v0.8.1**: my own name appeared twice in the sync plan: my own addon messages come back to me, and `who == UnitName("player")` missed "Name-Realm"
  (connected realms), so I was added to `members` as a teammate. New `IsMe()` (strips the realm) is used for the self-check in `OnMessage`. New first line
  "Players: me, Ann, Bob" (`PlayersLine`, each name once, with version tags) at the top of the sync plan and the by-quest view.
- **v0.8.2**: `IsMe()` now also normalises (lowercase, no spaces/hyphens) and accepts "<my name><all or the start of my realm name>", for a user whose character
  showed up twice ("Skade" and "Skade Stormr"). Added `/p13 questsdebug` (prints UnitName / GetUnitName / realm and every stored teammate key, flagging any that
  IsMe matches) - run it if a duplicate still appears. Not confirmed in game what the second name actually was.
- **v0.8.3**: clicking one of your quests in the quests window now TRACKS it (`SelectInGame`): `C_QuestLog.AddQuestWatch(id)` or classic `AddQuestWatch(index)`
  + `QuestWatch_Update`, and `C_SuperTrack.SetSuperTrackedQuestID(id)` where it exists; no quest log / map window is opened any more. Prints "Tracking: <quest>".
  (Classic Era caps the tracker at 5 quests, the game then refuses with its own message.)
- **v0.8.4**: sync that "kept updating/removing/adding" - suspected cause: names. `GroupNames()` (roster) used "Name-Realm" when `UnitName(unit)` returned a realm and
  plain "Name" when not (the realm loads late), so `OnRoster` saw people join/leave over and over (-> hello + full resend each time) and deleted members whose stored key
  was spelled differently. Now `GroupNames()` = plain names only; `KeyInGroup(key)` / `FindMember(name)` match a stored key however it was spelled (Norm = lowercase, no
  spaces/hyphens; "name" + realm or the start of it). MapDraw got the same fix. Your own name is shown as it looks to others (`myNetName`, learned from your own echoed
  messages, e.g. "Skade Stormr") via `MyName()`. `/p13 questsdebug` also prints counters (hellos sent, full lists sent/applied, newcomers seen, messages by kind) - if the
  refreshing continues, those numbers show which part repeats. Not verified in game.
- **v0.8.5**: map drawing - "Clear all" button (row order 33; shown whenever any line is on the map, whoever drew it): `ClearAll()` removes every stroke and sends
  `A`; receivers clear everything too and print who did it. `/p13 mapdraw clear all` does the same. Older clients ignore `A`.
- **v0.8.6**: sync plan "Catch up" also lists quests a teammate has FINISHED that you haven't (even ones nobody holds now: ids come from `seen` + the teammates' `done`
  sets). Each such quest shows every player: "finished" (blue) / progress (green/amber) / "not started". Click = track it if it's yours, else how-to-get-it panel.
  Only quests whose id is in `seen` (anything in anyone's log, plus prerequisite / exclusive / parent ids via `ns.QuestRelated`) can be known as finished - the "D" reports
  cover nothing else. Note exclusive-with quests a teammate chose instead may show up here too.
- **v0.9.0 faster sync** (QuestShare protocol): quests travel as compact records packed several to a message (`V^id:state:+3/10,-;...`, ~15-25 bytes each instead of a
  ~200-byte `Q` per quest). The wording (title, objective templates with `{c}` for the count) is sent once per quest as `T`, asked for with `N^id,id,...`, and cached in
  `P13TweaksDB.questText` (cap ~6000 entries); `BuildQuest` re-assembles "Boars slain: 3/10" from template + count, falling back to QuestieDB's name / "Quest <id>".
  `SendQuests()` uses `V` only when `Modern()` (every known member/incoming list has version >= 0.9.0, demos ignored), else the old `Q` per quest, so older clients keep working.
  A full list is held until its `E` arrives AND any unknown wording has been delivered (`incoming[who].need` / `gotE`; the 3 s quiet rule still ends a stuck wait; late `T`
  rebuilds stored quests via `RefreshQuestText`). Old `Q` messages also seed the cache. Typical full sync: ~2-3 messages instead of one per quest (first ever sync with a
  teammate still costs one `T` per quest you don't know). Stored quests carry `.raw` (the compact objective string). Fingerprint "skip if unchanged" NOT done yet.
  Untested with a real second player - `/p13 questsdebug` shows received message counts per kind (V/N/T/E...).
- **v0.9.1**: a quest change on one client reaches the others at about the same moment: my log is re-read 0.25 s after any of `MINE_EVENTS` (QUEST_LOG_UPDATE,
  UNIT_QUEST_LOG_CHANGED, QUEST_ACCEPTED, QUEST_REMOVED, QUEST_TURNED_IN, QUEST_WATCH_UPDATE; registered with pcall) - was 1 s after QUEST_LOG_UPDATE only - and only the changed
  quest goes out as a one-record `V` (or a `Q` for old clients). The receiving window refreshes ~0.2 s later. Live deltas still apply immediately (only full lists are held back).
- **v0.9.2 FollowClick** (new file `Features/FollowClick.lua`, in both .tocs - full game restart once): Shift + left-click a unit frame portrait follows that player. Sets the
  frame's secure attributes `shift-type1 = "macro"`, `shift-macrotext1 = "/follow mouseover"` on PartyMemberFrame1-4, CompactPartyFrameMember1-5, CompactRaidFrame1-40 and TargetFrame
  (out of combat only; `Apply()` retried on PLAYER_REGEN_ENABLED, re-run on GROUP_ROSTER_UPDATE because compact frames appear/disappear). Turning the option off removes only the attributes we set.
  Option `followClick` (Quests tab > Group). Relies on the game honouring modifier attributes on its own secure unit frames and on `mouseover` being the clicked unit - not verified in game.
- **v0.9.3**: Shift-click a teammate's name in the teammates' quests window follows them. `ApplyFollowButtons(list)` overlays pooled `SecureActionButtonTemplate` buttons
  (`shift-type1="macro"`, `shift-macrotext1="/follow <name>"`) on name areas collected during `RefreshWindow` (`e.follow` for the by-player headers, `c.follow` for cells: the side-by-side
  column headings and the "Players:" line, which is now cells, two names per row). Secure buttons can't be moved/changed in combat, so the call returns early then (they keep the last setup).
  `KeyInGroup(key)` now also returns the plain in-game name used in the macro. Uses option `followClick`. Not verified in game.
- **v0.10.0 MapQuestHints** (new file `Features/MapQuestHints.lua`, in both .tocs - full game restart once): "!" markers on the world map at the quest giver of quests teammates
  FINISHED (blue) that you haven't, plus (option `mapQuestHintsHas`) quests they currently HAVE (green); greyed when `ns.WhyCantTake` says you can't take it (tooltip shows the first reason).
  Data: `ns.QuestHints(includeHas)` (QuestShare: members' `done` sets / quests, minus my done/log) + `ns.QuestGiverPoints(id)` (QuestWhere: `startedBy` NPC/object spawns up to 12 points,
  faction-filtered, cached; returns points, requiredLevel). Positions for the shown map: same uiMap directly, else via `GetWorldPosFromMapPos` -> `GetMapPosFromWorldPos(cont, pos, mapID)`
  (only kept inside 0..1). Same-giver quests share a marker (grouped on a 1/150 grid). Marker layer sits in `sc.Child` and is raised above the map like MapDraw's (`RaiseLayer`, once a second).
  Hints recomputed every 3 s while the map is open. Options `mapQuestHints` (+ "Hints: on/off" map button, order 36) and `mapQuestHintsHas`. Click = user waypoint on the giver.
  Untested in game; the demo teammates' fake quests have no QuestieDB record so they can't show markers.
- **v0.10.1 last-known log**: teammates' quests are saved in `P13TweaksDB.lastKnown[name] = { t, version, level, race, class, numQuests, quests, done }` (references to the live tables, so they
  hold the last state when the teammate leaves; `RememberAll()` runs 5 s after data changes, when the group changes and after a list is applied; pruned to 30 days / 12 people by `PruneKnown`).
  `SyncGhosts()` (login, roster changes, list applied, 1 s after any message) puts saved teammates with no live data into `members` as `ghost = true` (`lastSeen`); a message from a ghost's name
  drops the ghost. Ghosts show in every view tagged "(last known 2 h ago)" / "(offline)" and count for Catch up, side-by-side, by-quest, by-player and the map hints; they are skipped by: Modern(),
  NeededBySomeone / Share all, the plan's `Others()` (share / ask / blocked), tooltips, follow buttons, "Ask again" (live only via `FindMember(name, true)`) and the group-leave prune. Option
  `questShareRemember` (off deletes the saved copies). Not tested with a real second player.
- **v0.10.0 MapQuestHints** also in this push-set: see its entry above.
- **v0.10.2**: the window's "Ask again" button is now **Sync**: "Syncing..." (disabled) while `IsSyncing()`, greyed "Synced" once a sync has finished and someone live is here
  (`synced` flag: set by `ApplyIncoming` or when `StartSync`'s 8 s window ends with live teammates; cleared by `StartSync`), otherwise "Sync" (enabled; runs `AskAgain`). Button = `win.askBtn`, updated in `RefreshWindow`.
- **v0.11.0 automatic sync (fingerprints)**: no manual sync button any more (replaced by a status text "Syncing..." / "Synced"; `/p13 sync` still exists as a fallback = old `AskAgain`).
  Every client announces `F^<hash>^<n>` (`Fingerprint()` = djb-style hash of the sorted `EncodeRecord`s of its quest log) after its quests change (1 s debounce), after finishing a full list,
  when the window opens and every 30 s (ticker). A receiver compares it with `Fingerprint(members[who].quests)` (`CheckFingerprint`); on mismatch it waits 3 s (a delta may be in
  flight) and, if still different, sends `Y^<name>` (at most once per 20 s per person) and the named client answers with a full list (C...E). `F` from someone I have no live copy of
  also triggers `Y`. Lists that came in the old `Q` format (`m.legacy`) are not compared. `m.sync` = true/false/nil feeds the status text. Opening the window no longer sends hello/full.
  Also: quests I hold that a teammate already finished are flagged ("- finished by Ann" in by-quest / by-player, "[done]" in side by side, a chat line when the "D" arrives, Catch up section).
- **v0.11.1**: FollowClick also follows a player you Shift+left-click in the 3D world: hidden `SecureActionButtonTemplate` "P13TweaksFollowWorld" (macro `/follow [@mouseover,help,nodead] mouseover`)
  bound with `SetOverrideBindingClick(worldBtn, true, "SHIFT-BUTTON1", ..., "LeftButton")` (replaces the default Shift+click on the world; option `followClickWorld`). Out of combat only.
  Party frames: also the newer `PartyFrame.MemberFrame1-4`. `/p13 followdebug` lists the unit frames found, whether Shift-click follow is set on each, and what Shift+left-click is bound to
  - use it if the portrait click doesn't work (the portrait path relies on the game honouring `shift-type1` on its own secure unit frames; not verified in game).
- **v0.12.0 TaggedMarks** (new file `Features/TaggedMarks.lua`, in both .tocs - full game restart once): a skull (raid-target icon 8) above the nameplate of every enemy a group member is TARGETING
  ("tagged" here = targeted; the game has no addon-readable "who hit first"). Every 0.2 s: collect `UnitGUID(partyNtarget / raidNtarget)` of alive attackable targets, then for each
  `C_NamePlate.GetNamePlates()` plate whose unit GUID matches, show a child frame anchored above `plate.UnitFrame`; hidden on `NAME_PLATE_UNIT_REMOVED` / when no longer targeted. Works with
  teammates who lack P13Tweaks. Needs enemy nameplates on in the game's settings. Option `taggedMarks` (Combat tab > Group). Not verified in game.
- **v0.13.0 completed-quests sync**: the old "D" reports only covered quests someone had in a log (`seen`), so a teammate's earlier quests were invisible. Now `F^hex^n^chash` carries a hash
  of everything the sender completed (`CompletedList()` = `C_QuestLog.GetAllCompletedQuestIDs` / `GetQuestsCompleted`; cached in `compCache`, dirtied when a quest leaves the log). A teammate whose
  `m.doneHash` differs sends `Z^<name>` (at most once a minute) and gets the list as `K^count^chash^part^parts^data` (sorted ids, gaps in base-64 varints, 200 chars a message; decoded into `m.done`,
  keeping single D reports). `DoneCandidates()` turns those (possibly thousands) into <= 40 "reasonable now" quests (QuestieDB `ns.QuestLevelInfo`: required level <= mine, quest level >= mine-10; at most 80 QuestieDB
  lookups per call, the rest next time) for the sync plan's Catch up section and the map hints (`ns.QuestHints` uses them + the old `seen` quests). The C list-start keeps a teammate's `done` set. Only 0.13.0+ clients
  send/answer these; older ones are unaffected. Untested in game.
- **v0.13.1**: map hints also mark quests I HAVE that a teammate already finished: a gold "?" (ActiveQuestIcon) at the quest's HAND-IN point (QuestieDB `finishedBy`; falls back to the giver) via new
  `ns.QuestFinisherPoints(id)` (QuestWhere: `PointsFor(id, field)` shared with `QuestGiverPoints`). `ns.QuestHints` adds those entries with `mine = true` (from `FinishedBy(id)`, no "can't take" reasons);
  the tooltip says "<names> already finished this - you have it (hand-in point)". Needs the teammate's finished data (K list on 0.13.0+, or a D report on older versions) and QuestieDB.
- **v0.13.2**: the gold "?" for my quests that a teammate finished is now placed where the quest's WORK is done, not at the hand-in: `ns.QuestObjectivePoints(id)` (QuestWhere) gathers spawn points
  from QuestieDB `objectives` ([1] creatures, [2] objects, [3] items -> `npcDrops`, [5] kill-credit groups; <= 14 creatures, <= 6 points each, <= 60 total; falls back to the hand-in
  point), and MapQuestHints collapses the points on the shown map to ONE marker at the middle of the busiest cluster (within 6 % of the map). `ns.QuestFinisherPoints` is still the fallback.
- **v0.13.3**: the gold "?" for my quests a teammate finished moves to the HAND-IN point once I've finished the quest's objectives (`q.state == 1` -> hint `.ready`, uses
  `ns.QuestFinisherPoints`; otherwise still the work area via `QuestObjectivePoints` with the cluster collapse). Tooltip says which. `convCache` keys carry the ready flag.
- **v0.13.5** (QuestShare): other classes' class quests are hidden from every teammate view, tooltips, "finished by" and map hints unless I can take them too (`ClassLocked(id)` /
  `Visible(m)`, from QuestieDB `requiredClasses`; no QuestieDB = nothing hidden).
- **v0.13.6**: "By quest" is ordered by quest chain: each quest is nested under the nearest listed prerequisite (`preQuestSingle/Group/parentQuest`, up to 8 steps back), indented with an arrow.
- **v0.13.7 / 0.13.9**: "By quest" teammate lines are Shift-click-follow targets; my own line ("You") is now listed under each quest.
- **v0.13.8** (FollowClick): world Shift-click no longer uses a SHIFT-BUTTON1 override binding (never fired on the 3D world); it hooks WorldFrame OnMouseDown/OnMouseUp and calls
  `FollowUnit(name)` (drag > 8 px = camera turn, ignored). UNTESTED - `FollowUnit` may be protected on this client.
- **v0.13.10**: `SyncGhosts` only shows saved ("last known") teammates who are still in the group (offline members); anyone who left is not shown. Saved data is kept on disk.
- **v0.14.0-0.14.3 BagMiddleSort** (new file, in both .tocs; option `bagMiddleSort`, Towns > Bags): middle-click a bag slot sorts. Slot hooks (OnMouseDown/Up) + a GLOBAL_MOUSE_UP
  fallback; default bags use `C_Container.SortBags`/`SortBags`; Bagnon/BagBrother frames (have `SortItems`, `IsCached`) call their own `SortItems()` (the cleanup button action).
  `/p13 bagdebug` shows what the mouse is over. UNTESTED in game; needs a full restart (new file).
- **v0.14.4 Profession trainer submenu** (Features/ProfCap.lua): the portrait menu now has one "Mark closest Profession Trainer" submenu listing ALL_PROFS (every profession; Inscription/Jewelcrafting gated by build; unlearned ones greyed but still work via SecondaryProf stand-in). `/p13 prof <name>` also searches ALL_PROFS. Untested in game.
