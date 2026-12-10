# P13Tweaks farming – handoff

Read this before working on farming. Farming is a part of P13Tweaks (files `Farm\*.lua`, the /p13 **Farming**
tab). It began as a separate addon, 0xFarm (2026-11-30 to 2026-12-06, last standalone version 0.35.2). On
2026-12-06 it was merged in (P13Tweaks 0.33.0) and fully adopted (0.34.0). Nothing called 0xFarm is left for the
user: no addon, window, minimap button, slash command, chat prefix or saved variable of that name.

## What it does

It surveys zones as you play (World of Warcraft Forever, client folder `_forever_`, Interface 16001, Lua 5.1). It
records:
- where each kind of mob spawns, and how exactly each location is known;
- levels, drops per mob and level, and respawn times;
- when a zone's survey is complete ("survey goal met");
- what each zone is worth to farm (gold/hour), ranked per character.

The data is collected only in game. Reading the game's memory and sniffing its network traffic were ruled out
because they break the Terms of Service. Bryan also decided not to import or trust QuestieTrace's data, so don't
suggest that again unless Bryan raises it.

## Where things are

- **Source:** `P13Tweaks\Farm\*.lua`, loaded by both .toc files after `Features\MinimapButton.lua`, sharing
  P13Tweaks' `ns`. Textures: `P13Tweaks\Media\Dot.tga`, `Blob.tga`. Edits go live after `/reload`; a new file needs
  a full game restart.
- **Saved data:** `P13TweaksDB.farm` (`ns.DB`: zones, cells, points, kills, settings like `showMap`...) and
  `P13TweaksDB.farmArchives`, in `WTF\Account\<account>\SavedVariables\P13Tweaks.lua` (~5.5 MB). The game only
  writes this file on reload, logout or quit; edit it only while the game is closed, and check its contents first.
  Farm/Core.lua still moves any leftover old globals `OxFarmDB` / `OxFarmArchives` into it (harmless if absent).
  Backups from the merge, next to it: `P13Tweaks.lua.pre-farm-merge` (P13 only, before the merge) and
  `P13Tweaks.lua.pre-farm-migrate` (both, before the data moved into P13TweaksDB).
- **UI:** the /p13 window widens to 620 px on the Farming tab (LAYOUT `width = 620` in Options.lua). The farm pages
  (Zone / Wealth / Options / mob page) are built lazily the first time the tab is shown (`ns.customPages.farm` in
  UI.lua). `ns.ToggleUI()` opens /p13 on the Farming tab (or closes it). Shift-click on the P13 minimap button and
  right-click on the farm tracker call it.
- **Commands:** `/p13 farm` opens the tab; `/p13 farm zone | drops | export [points|loot] [all] | map | grid |
  announce | reset [all]`.
- **Detailed history up to the merge:** Claude's memory file `oxfarm-project.md` in the `Desktop\test` project's
  memory folder (`~\.claude\projects\C--Users-bryan-Desktop-test\memory\`). After the merge: P13Tweaks' HANDOFF.md.

## Files (in `.toc` load order)

| File | What it does |
|---|---|
| Survey.lua | 40×40 survey squares per map; spawn locations per mob (matching, splitting, confidence), `ns.Frontier`, `ns.Stats` |
| Map.lua | World map layer: heatmap (drawn first, even when the overlay is off), then yellow (frontier) and purple (revisit) squares and round dots coloured by confidence (overlay on only), hover tooltip with same-mob highlight |
| Loot.lua | Kill records (coin, items, empty, level, version, character), `ns.DropStats` |
| Drops.lua | `ns.ItemInfo` (safe), item kinds (own / world / quest), drop-table completeness |
| Drift.lua | Detects loot-table changes (two-proportion z-test, \|z\| ≥ 3.5); "use only kills since" |
| Witness.lua | Witnessed spawns and respawn times, `ns.RespawnEstimate` |
| Watch.lua | Automatic watch: standing still within 1 yd for 5 s starts it, moving 3 yd stops it. Samples nameplates; reports "Gained: …" in chat |
| Precision.lua | Distance-ring clues per location, solved to a position with ±yd accuracy |
| Wealth.lua | Prices (TSM `DBRegionSaleAvg`, then Auctionator, then vendor), value per kill, kill pace, zone gold/hour, ranking |
| Heat.lua | Mob, item and wealth heatmaps (world map and minimap) |
| Goal.lua | The 6 checks for "survey goal met" (`ns.GOAL` thresholds) |
| Guide.lua | On-screen tracker "Farming": title (plus watch status and heatmap label), progress bars, Next task, Currently Selected, kill % |
| Archive.lua | Save, restore, merge and delete archives; automatic archive before anything destructive (newest 5 kept) |
| Core.lua | Recording, sweep ticker, `/p13 farm` commands, ignore and reset, CSV export, data setup/migration |
| Monitor.lua | Farming Monitor window (option `farmMonitor`, /p13 monitor): items (CHAT_MSG_LOOT self strings) and coin (PLAYER_MONEY gains) while open, valued at vendor and AH (`ns.VendorPrice` / `ns.AHPrice` from Wealth.lua); "By mob" button switches the list to kills per kind of mob (farm kill records since the session start), click a mob to toggle its heatmap (`ns.ToggleHeat`, map of its newest kill); Restart button; closing ends the session; survives /reload (`P13TweaksDB.farmMonitorData`) |
| UI.lua | The Farming tab. Pages: Zone (goal checklist, mob table, Items table with a search box (item or mob name), top 10 and "+ N more") / Wealth / Options (options incl. map overlay, then archives, then reset) |

## Forever client quirks (verified)

- The global `GetItemInfo` exists but errors when called. Use `C_Item.GetItemInfo` inside pcall (`ns.ItemInfo`).
- `Texture:SetAlpha` wipes the alpha set through `SetVertexColor`. Put transparency only in `SetVertexColor`.
- Addons can't use `COMBAT_LOG_EVENT_UNFILTERED`, and some values are secret (guard them with `issecretvalue`).
- Creature GUIDs are scrambled, so the spawn time can't be decoded from them.
- Use an own popup frame (`ns.Confirm`, FULLSCREEN_DIALOG so it's above /p13), not StaticPopup.
- Hiding an EditBox drops its keyboard focus, and clicking the game world does not. The Items search box is a
  persistent frame that is only hidden when the page doesn't draw it (`searchDrawn` in `ns.RefreshUI`).
- Macro `/castsequence` works, but `reset=0` breaks it (found 2026-12-02 with a Cheetah/Hawk aspect macro).

## Bryan's standing preferences

- **Simple, uncluttered UI.** Bryan asked for these to be removed; don't re-add any of them unless asked:
  - the Next arrow, Next distance and Next highlight on the map;
  - cyan halos;
  - the map toggle button;
  - the status badge and traffic-light colours;
  - "Should be back now" and "Survey in progress";
  - the manual watch controls;
  - the kill-goal setting, which is fixed at 100 and shown as a coloured %;
  - a separate farm minimap button (removed 0.33.1) and a separate farm window (now the /p13 tab).
- Users see the word "Locations" (spawn locations). Code still calls them points. Avoid "Spots" and "Spawns".
- Watching is automatic only, and watch info appears only in the tracker title and chat.
- Deferred by Bryan; don't build unless asked:
  - watch step 2 (direction from nameplate positions);
  - an "always record" override for farmable critters.
- Parked: if the saved file gets large, fold old kills into per-level tallies.

## Open items

- **Untested in game:** the Farming tab inside /p13 (0.34.0), and from the standalone days: Items table, region
  sale prices, quest items excluded, top 10 with expand, Items search box and its focus, world-map heatmap with
  the overlay off. Also the whole Farming Monitor (0.35.37-41, Monitor.lua: new file, needs a full game restart):
  loot-chat patterns, coin from PLAYER_MONEY, By mob view, click-to-heatmap, heatmap cleared on close.
- **Bags sometimes won't close (2026-12-06):** the farm code was checked and has no bag, keybinding, hook or
  stray-global code; Bryan thinks it's another addon. Bryan declined making the search box drop focus on an
  outside click; don't add it unless asked.
- **Offered, no answer yet:**
  - a simple map mode that hides survey squares by default;
  - fixing precision clues being lost when an archive is merged (the merge rebuilds points from sightings);
  - removing "goal x/6 checks" from the tracker's Also line.
- **Planned later:** a value-based stop once TSM prices are fully used.

## How to work on it

Edit `Farm\*.lua`, bump P13Tweaks' version (Version.lua and `## Version` in both .toc files), and tell Bryan to
`/reload` (a new file needs a full restart and goes into both .toc files). Errors show with
`/console scriptErrors 1`, which stays on through reloads.
