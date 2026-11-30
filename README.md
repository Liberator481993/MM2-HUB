# MM2 Trade Helper

Mobile-first MM2 Trade Helper for Arceus X / Delta. No Roblox Studio or Rojo workflow.

## Loadstring

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/MM2_TradeHelper_LiveLoader.lua?v=20261130-player-profile-total-04"))()
```

The loader fetches the UI and the live Supreme Values engine from the same branch.

## Live data pipeline

- Supreme Values pages are fetched from `https://supremevalues.com/mm2/`.
- The engine fetches the 11 tradable Supreme value categories, parses item rows from their image-path delimiters (with HTML-layout fallbacks), and keeps every exact item match it can verify. Unknown or ambiguous items stay unvalued instead of blocking all successfully matched prices.
- Values are matched against `ReplicatedStorage.Database.Sync` (`Item` or `Weapons`, plus `Pets`) using item name, item type, rarity, year and Chroma flag. Normal and Chroma variants remain separate by internal item ID; image IDs are an additional trade-tile lookup.
- Ambiguous matches are left unvalued instead of guessing.
- Inventory is read from `ReplicatedStorage.Modules.InventoryModule` → `MyInventory.Data.Weapons/Pets`; duplicate quantities are counted, the in-app inventory list updates automatically, native inventory tiles receive value badges when their GUI structure is recognized, and unmatched items remain visible as `Без цены`.
- The native MM2 player list and the opened View Profile window show the player's Supreme Total Value. When a profile is open, the engine first reads `ViewProfileModule.PlayerInventories` — the exact generated inventory MM2 is already displaying, including stack `Amount` fields and the resolved Evolution stage. Before a profile is opened, it can use MM2's own `Remotes.Extras.GetFullInventory` profile request and the raw `Weapons.Owned`, `Pets.Owned` and `Uniques` data. Duplicate quantities are multiplied and profile-name aliases are resolved back to canonical MM2 database IDs. Recognized MM2 items with no numeric Supreme listing contribute `0` to the Supreme numeric total; an item whose MM2 identity cannot be resolved is never silently counted as zero. Profile results are cached for 30 seconds and refreshed in the background. A complete first-pass Supreme load across all 11 value categories is required before a profile total is shown; a partial source download cannot silently produce a smaller total. The player total uses the same valuation mode as Trade Checker; changing between Supreme Values and Rarity Weighted recalculates cached totals immediately.
- Profile totals are displayed as a plain numeric value only after every returned item has been resolved to an MM2 database record. If an item identity is genuinely unknown, the profile label reports that item mapping is required instead of presenting a false exact sum. If the profile request fails, the label retries; it does not invent a total.
- Opening an MM2 player profile also adds the same Supreme value badges to recognized inventory item tiles.
- Active trades are read from `TradeGUI` / `TradeGUI_Phone`; item badges and both-side totals are overlaid on the active trade UI, the Trade Checker and helper preview follow live offer changes, and the helper polls for trade changes every 1.5 seconds. The selected Rarity Weighted mode is also applied to the native trade summary.
- Supreme Values refresh automatically every 15 minutes; unavailable categories do not erase the last good prices, and a partial update is clearly marked.

## Current limitations

- Trade history is intentionally empty; no fake trades are generated.
- Items without a verified numeric value are marked `N/A` / `Без цены` and excluded from numeric totals; incomplete trades cannot receive WIN / FAIR / LOSE.
- The displayed total is the sum of Supreme numeric values for all recognized weapons and pets, multiplied by their owned quantities. Recognized items absent from Supreme's numeric value list count as `0` in that value system. Unknown MM2 item IDs must be mapped before a complete total can be shown. Profile access is limited to the inventory MM2 itself returns through its profile system.
- Trade history is not persisted, so historical profit charts are intentionally hidden rather than showing invented data. Trade-request and completed-trade notifications are not connected yet.
- Only the Value currency is enabled; USD / Robux demo conversion rates were removed.
- Supreme Values is the only connected price source; notification triggers are not connected, and the UI marks them as unavailable instead of offering inactive toggles. Inventory values currently use the Badge display style.

## Automated source validation

GitHub Actions builds the official Luau compiler (pinned to Luau 0.748) and compiles the loader, UI and Supreme engine on pushes and pull requests. This catches Luau syntax/compiler errors before a build is handed over. It does not emulate Roblox services or prove executor/game compatibility.

## Runtime verification

A live Arceus X session is not available from the repository editor. Runtime compatibility with a specific executor is therefore not claimed until verified in-game.
