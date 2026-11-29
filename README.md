# MM2 Trade Helper

Mobile-first MM2 Trade Helper for Arceus X / Delta. No Roblox Studio or Rojo workflow.

## Loadstring

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/MM2_TradeHelper_LiveLoader.lua?v=20261129-player-totals-01"))()
```

The loader fetches the UI and the live Supreme Values engine from the same branch.

## Live data pipeline

- Supreme Values pages are fetched from `https://supremevalues.com/mm2/`.
- The engine fetches the 11 tradable Supreme value categories, parses item rows from their image-path delimiters (with HTML-layout fallbacks), and keeps every exact item match it can verify. Unknown or ambiguous items stay unvalued instead of blocking all successfully matched prices.
- Values are matched against `ReplicatedStorage.Database.Sync` (`Item` or `Weapons`, plus `Pets`) using item name, item type, rarity, year and Chroma flag. Normal and Chroma variants remain separate by internal item ID; image IDs are an additional trade-tile lookup.
- Ambiguous matches are left unvalued instead of guessing.
- Inventory is read from `ReplicatedStorage.Modules.InventoryModule` → `MyInventory.Data.Weapons/Pets`; duplicate quantities are counted, the in-app inventory list updates automatically, native inventory tiles receive value badges when their GUI structure is recognized, and unmatched items remain visible as `Без цены`.
- Online players in the MM2 leaderboard receive a `Σ Total Value` label beside their name/level. The same Supreme Engine reads the public profile inventory through the in-game `Remotes.Extras.GetFullInventory` profile path, counts duplicate stacks, pets and unique/evolved weapons, and caches each result for 90 seconds. Requests are queued one at a time; failed requests are retried after a cooldown. Unknown item prices are not guessed: partial inventories show a lower-bound total (`≥`), while unavailable profile data shows `—`.
- Opening an official player profile also gets the normal item value badges when the profile inventory tiles are recognized.
- Other players' inventory totals use MM2's own profile `GetFullInventory` request (the same RemoteFunction used when the native View Profile screen opens). The shared Supreme engine values `Weapons.Owned`, `Pets.Owned` and separately stored `Uniques`, including Evolution stages; repeated quantities are multiplied, a 90-second cache avoids repeated requests, and incomplete scans are displayed as approximate rather than as exact totals. The player-list badge appears while the native leaderboard is open; profile item tiles also receive value badges when visible.
- Active trades are read from `TradeGUI` / `TradeGUI_Phone`; item badges and both-side totals are overlaid on the active trade UI, the Trade Checker and helper preview follow live offer changes, and the helper polls for trade changes every 1.5 seconds. The selected Rarity Weighted mode is also applied to the native trade summary.
- Supreme Values refresh automatically every 15 minutes; unavailable categories do not erase the last good prices, and a partial update is clearly marked.

## Current limitations

- Trade history is intentionally empty; no fake trades are generated.
- Items without a verified numeric value are marked `N/A` / `Без цены` and excluded from numeric totals; incomplete trades cannot receive WIN / FAIR / LOSE.
- Player totals are exact only when every returned item has a matched Supreme numeric value. If MM2 withholds a profile response or an item is unmapped, the badge shows `N/A` or an approximate (`≈`) total; it never invents missing prices. Profile access is limited to the inventory MM2 itself returns through its profile system.
- Trade history is not persisted, so historical profit charts are intentionally hidden rather than showing invented data. Trade-request and completed-trade notifications are not connected yet.
- Only the Value currency is enabled; USD / Robux demo conversion rates were removed.
- Supreme Values is the only connected price source; notification triggers are not connected, and the UI marks them as unavailable instead of offering inactive toggles. Inventory values currently use the Badge display style.

## Automated source validation

GitHub Actions builds the official Luau compiler (pinned to Luau 0.748) and compiles the loader, UI and Supreme engine on pushes and pull requests. This catches Luau syntax/compiler errors before a build is handed over. It does not emulate Roblox services or prove executor/game compatibility.

## Runtime verification

A live Arceus X session is not available from the repository editor. Runtime compatibility with a specific executor is therefore not claimed until verified in-game.
