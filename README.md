# MM2 Trade Helper

Mobile-first MM2 Trade Helper for Arceus X / Delta. No Roblox Studio or Rojo workflow.

## Loadstring

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/MM2_TradeHelper_LiveLoader.lua?v=20261129-player-totals-03"))()
```

The loader fetches the UI and the live Supreme Values engine from the same branch.

## Live data pipeline

- Supreme Values pages are fetched from `https://supremevalues.com/mm2/`.
- The engine fetches the 11 tradable Supreme value categories, parses item rows from their image-path delimiters (with HTML-layout fallbacks), and keeps every exact item match it can verify. Unknown or ambiguous items stay unvalued instead of blocking all successfully matched prices.
- Values are matched against `ReplicatedStorage.Database.Sync` (`Item` or `Weapons`, plus `Pets`) using item name, item type, rarity, year and Chroma flag. Normal and Chroma variants remain separate by internal item ID; image IDs are an additional trade-tile lookup.
- Ambiguous matches are left unvalued instead of guessing.
- Inventory is read from `ReplicatedStorage.Modules.InventoryModule` → `MyInventory.Data.Weapons/Pets`; duplicate quantities are counted, the in-app inventory list updates automatically, native inventory tiles receive value badges when their GUI structure is recognized, and unmatched items remain visible as `Без цены`.
- The native MM2 player list shows each online player's Supreme Total Value underneath their username in the player row. The same engine reads the inventory returned by MM2's own `Remotes.Extras.GetFullInventory` profile request, including `Weapons.Owned`, `Pets.Owned`, unique weapons and Evolution stages. Duplicate quantities are multiplied. Visible player rows are scanned one at a time, cached for 90 seconds (90-second cache), and retried after a 25-second cooldown. The player total uses the same valuation mode as Trade Checker; changing between Supreme Values and Rarity Weighted recalculates cached totals immediately.
- Unknown item prices are never guessed or counted as known value: when some items are unmapped, the badge shows a lower-bound total (`≥`); if no price is known it shows `N/A`, and if MM2 does not return the profile inventory it also shows `N/A`.
- Opening an MM2 player profile also adds the same Supreme value badges to recognized inventory item tiles.
- Active trades are read from `TradeGUI` / `TradeGUI_Phone`; item badges and both-side totals are overlaid on the active trade UI, the Trade Checker and helper preview follow live offer changes, and the helper polls for trade changes every 1.5 seconds. The selected Rarity Weighted mode is also applied to the native trade summary.
- Supreme Values refresh automatically every 15 minutes; unavailable categories do not erase the last good prices, and a partial update is clearly marked.

## Current limitations

- Trade history is intentionally empty; no fake trades are generated.
- Items without a verified numeric value are marked `N/A` / `Без цены` and excluded from numeric totals; incomplete trades cannot receive WIN / FAIR / LOSE.
- Player totals are exact only when every returned item has a matched Supreme numeric value. Unmapped items are excluded and leave a lower-bound (`≥`) total; when the profile request fails or no items can be valued, the badge shows `N/A`. Profile access is limited to the inventory MM2 itself returns through its profile system.
- Trade history is not persisted, so historical profit charts are intentionally hidden rather than showing invented data. Trade-request and completed-trade notifications are not connected yet.
- Only the Value currency is enabled; USD / Robux demo conversion rates were removed.
- Supreme Values is the only connected price source; notification triggers are not connected, and the UI marks them as unavailable instead of offering inactive toggles. Inventory values currently use the Badge display style.

## Automated source validation

GitHub Actions builds the official Luau compiler (pinned to Luau 0.748) and compiles the loader, UI and Supreme engine on pushes and pull requests. This catches Luau syntax/compiler errors before a build is handed over. It does not emulate Roblox services or prove executor/game compatibility.

## Runtime verification

A live Arceus X session is not available from the repository editor. Runtime compatibility with a specific executor is therefore not claimed until verified in-game.
