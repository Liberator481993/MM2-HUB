# MM2 Trade Helper

Mobile-first MM2 Trade Helper for Arceus X / Delta. No Roblox Studio or Rojo workflow.

## Test loadstring

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Liberator481993/MM2-HUB/feature/live-supreme-engine/MM2_TradeHelper_LiveLoader.lua?v=20261129f"))()
```

The loader fetches the UI and the live Supreme Values engine from the same branch.

## Live data pipeline

- Supreme Values pages are fetched from `https://www.supremevalues.com/mm2/`.
- The engine fetches the 14 Supreme category pages, parses item rows from their image-path delimiters (with HTML-layout fallbacks), and keeps every exact item match it can verify. Unknown or ambiguous items stay unvalued instead of blocking all successfully matched prices.
- Values are matched against `ReplicatedStorage.Database.Sync` using item name, item type, rarity, year, Chroma flag and, where available, Roblox asset image ID.
- Ambiguous matches are left unvalued instead of guessing.
- Inventory is read from `ReplicatedStorage.Modules.InventoryModule` → `MyInventory.Data.Weapons/Pets`; verified numeric values are shown on actual inventory item tiles.
- Active trades are read from `TradeGUI` / `TradeGUI_Phone`; item badges and both-side totals are overlaid on the active trade UI, and the helper polls for trade changes every 1.5 seconds.
- Supreme Values refresh automatically every 15 minutes; if a refresh fails, the last successfully loaded prices remain available.

## Current limitations

- Trade history is intentionally empty; no fake trades are generated.
- Items without a verified numeric value are shown as unvalued and excluded from totals.
- Historical statistics, trade export, and some notification controls are not connected yet.
- Only the Value currency is enabled; USD / Robux demo conversion rates were removed.

## Arceus X test checklist

1. Run the loadstring while in MM2.
2. Confirm the Trade Helper window opens and the Supreme Values load toast appears.
3. Open Item Database and confirm a non-zero item count.
4. Open Inventory and compare displayed item count / value with the in-game inventory.
5. Open a real trade with at least one item on both sides; confirm both sides and WIN / FAIR / LOSE update.
6. Test a duplicate stack, a Chroma, and an item that has no mapped value. Unknown items must never inherit a guessed value.
7. Close the trade; the panel should return to “ОЖИДАНИЕ”.

This branch is a test build. It has not yet been verified in Arceus X on a live MM2 session.
