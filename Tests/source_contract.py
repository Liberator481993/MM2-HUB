#!/usr/bin/env python3
"""Source-level contract checks for MM2 Trade Helper.

These checks do not replace Luau compilation or an in-game executor run.
They protect important integration and data-safety guarantees from accidental
regressions while the project is edited in GitHub.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
ENGINE = (ROOT / "Modules/SupremeEngine.lua").read_text(encoding="utf-8")
UI = (ROOT / "MM2_TradeHelper_UI.lua").read_text(encoding="utf-8")
LOADER = (ROOT / "MM2_TradeHelper_LiveLoader.lua").read_text(encoding="utf-8")
README = (ROOT / "README.md").read_text(encoding="utf-8")

checks = []

def check(name, condition):
    checks.append((name, bool(condition)))

check("loader fetches Supreme engine", 'fetchAndCompile("Modules/SupremeEngine.lua")' in LOADER)
check("loader fetches UI", 'fetchAndCompile("MM2_TradeHelper_UI.lua")' in LOADER)
check("loader destroys previous UI before reloading", 'previousUI.Destroy' in LOADER and LOADER.find("previousUI.Destroy") < LOADER.find("fetchAndCompile"))
check("loader stops previous engine", "previousEngine.Stop" in LOADER)
check("loader has cache-busting version", bool(re.search(r'CACHE_BUSTER\s*=\s*"\?v=[^"]+"', LOADER)))

for method in (
    "Load", "GetValueByName", "GetValueByTile", "GetItemDatabase",
    "GetInventory", "GetPlayerInventory", "GetCachedPlayerInventory",
    "GetPlayerInventoryError", "GetTrade", "SetFairPercent", "SetValuationSystem",
    "GetStatus", "SelfTest", "Stop",
):
    check(f"engine exposes {method}", f"function Engine.{method}(" in ENGINE)

check("UTF-8 multiplication quantity is handled", 's:sub(1, 2) == "×"' in ENGINE and 's:sub(-2) == "×"' in ENGINE)
check("Chroma rarity metadata is normalized in display names", 'rarity == "chroma"' in ENGINE and 'Chroma rarity display-name normalization failed' in ENGINE)
check("quantity is bounded", "n > 1000000" in ENGINE)
check("unknown inventory items remain visible", "unknown=not recognized" in ENGINE)
check("duplicate inventory quantities affect totals", "tonumber(value) or 0) * quantity" in ENGINE)
check("ambiguous names are rejected", "nameMap[n] = false" in ENGINE)
check("unmatched values are not guessed", "refusing guessed values" in ENGINE)
check("partial category outages retain old values", "not parsedByCategory[oldEntry.category]" in ENGINE)
check("failed empty load does not publish", "if count == 0 then" in ENGINE and "values, byName, byImage, dbItems, dbPets = newMapped" in ENGINE)
check("incomplete trade is not verdict-labeled", "if incomplete then" in ENGINE and "НЕ ВСЕ ПРЕДМЕТЫ ОЦЕНЕНЫ" in ENGINE)

check("other-player inventory uses MM2 profile RemoteFunction", "GetFullInventory" in ENGINE and "remote:InvokeServer(targetPlayer.Name)" in ENGINE)
check("profile totals wait for all Supreme value categories", "state.priceCoverageComplete" in ENGINE and "waiting for a full refresh" in ENGINE)
check("profile values can resolve by exact MM2 image ID", "byImage[image .. \"|\" .. tostring(chroma)]" in ENGINE)
check("ambiguous profile name/image mappings are not counted as zero", "if item and not ambiguous then return 0, nil, nil, true end" in ENGINE and "local ambiguous = imageAmbiguous" in ENGINE)
check("player profile inventory cache uses a 30-second TTL", "PLAYER_INVENTORY_CACHE_SECONDS = 30" in ENGINE)
check("failed player profile requests have a retry cooldown", "PLAYER_INVENTORY_RETRY_SECONDS = 25" in ENGINE)
check("player profile scans are serialized by the UI queue", "playerScanRunning" in UI and "task.wait(0.8)" in UI)
check("profile inventory aggregation keys by MM2 item ID", 'local key = (kind == "Pet" and "Pet:" or "Item:") .. tostring(id)' in ENGINE)
check("profile database aliases resolve to a canonical MM2 ID", "resolveProfileDatabaseItem" in ENGINE and "ambiguous database identity" in ENGINE)
check("recognized items without Supreme numeric listings contribute zero", "if item and not ambiguous then return 0, nil, nil, true end" in ENGINE)
check("profile quantities can be read from numeric or table records", "rawAmount.Amount or rawAmount.amount" in ENGINE and "rawAmount.Quantity or rawAmount.quantity" in ENGINE)
check("player profile totals follow the selected Trade Checker valuation mode", "recalculatePlayerInventoryTotal" in ENGINE and "profile total did not follow Trade Checker rarity weighting" in ENGINE)
check("profile inventory parses weapons, pets and unique weapons", "profile.Weapons.Owned" in ENGINE and "profile.Pets.Owned" in ENGINE and "profile.Uniques" in ENGINE)
check("opened profiles reuse MM2 native PlayerInventories", "ViewProfileModule" in ENGINE and "PlayerInventories" in ENGINE)
check("native profile inventory uses MM2-rendered weapon and pet sections", "generatedInventory.Data.Weapons" in ENGINE and "generatedInventory.Data.Pets" in ENGINE)
check("native profile parser does not double-add raw unique items", "raw Uniques list a second time" in ENGINE)
check("native profile inventory regression fixture verifies exact total", "native profile inventory total/stack aggregation failed" in ENGINE)
check("profile totals are not presented as partial numeric sums", '"НЕ ВСЕ ПРЕДМЕТЫ"' in UI and '"Total Value: item mapping required"' in UI)
check("player total badges are removed when engine stops", 'node.Name == "__MM2TH_PlayerTotal"' in ENGINE)

check("other-player inventory uses MM2 profile remote", 'FindFirstChild("GetFullInventory")' in ENGINE and "remote:InvokeServer(targetPlayer.Name)" in ENGINE)
check("profile inventory reads MM2 Weapons Owned", "profile.Weapons.Owned" in ENGINE)
check("profile inventory reads MM2 Pets Owned", "profile.Pets.Owned" in ENGINE)
check("profile unique and evolution items are included", "profile.Uniques" in ENGINE and "XPRequired" in ENGINE)
check("player profile inventory cache is bounded", "PLAYER_INVENTORY_CACHE_SECONDS = 30" in ENGINE and "PLAYER_INVENTORY_RETRY_SECONDS = 25" in ENGINE)
check("player profile scan is serialized", "playerInventoryBusy[cacheKey]" in ENGINE)
check("profile scans stop cleanly after unload", 'if stopped then\n        playerInventoryBusy[cacheKey] = nil' in ENGINE)
check("profile GUI item tiles receive native value badges", 'name:find("viewprofile", 1, true)' in ENGINE)
check("unresolved profile IDs stay distinct from recognized zero-value items", "unknown=not recognized" in ENGINE and "if item and not ambiguous then return 0, nil, nil, true end" in ENGINE and "status=unknown > 0 and \"partial\" or \"ready\"" in ENGINE)

check("bridge checks non-empty replacement database", "if not dbOk or #newDB == 0 then" in UI)
check("bridge swaps database only after validation", UI.find("if not dbOk or #newDB == 0 then") < UI.find("wipe(DB); wipe(DBIndex)"))
check("UI destroy stops engine", "if LiveEngine and LiveEngine.Stop then pcall(LiveEngine.Stop) end" in UI)
check("UI destroy clears global handle", "genv.MM2TH = nil" in UI)
check("UI bridge exposes other-player inventory scans", "function Bridge.GetPlayerInventory(target, force)" in UI and "function Bridge.GetCachedPlayerInventory(target)" in UI)
check("native player list totals are displayed", '"__MM2TH_PlayerTotal"' in UI and "refreshNativePlayerTotals" in UI)
check("opened MM2 profiles show a numeric total", '"__MM2TH_ProfileTotal"' in UI and '"Total Value: "' in UI and "collectNativeProfileTargets" in UI)
check("player total UI has no lower-bound or N/A labels", '"◆ ≥ "' not in UI and '"◆ N/A"' not in UI and '"◆ ~ "' not in UI)
check("player total is positioned by the username anchor", 'FindFirstChild("PlayerLabel", true)' in UI and "anchor.AbsolutePosition.X" in UI)
check("player totals show numeric values only after item identities resolve", '"НЕ ВСЕ ПРЕДМЕТЫ"' in UI and '"◆ " .. fmt(total, "Value")' in UI)
check("player inventory scans only visible leaderboard rows", "isNativeGuiVisible(row, playerGui)" in UI and "belongsToPlayerList(current, playerGui)" in UI)
check("player scans are rate limited", "PLAYER_BADGE_RETRY_SECONDS = 15" in UI and "task.wait(0.8)" in UI)
check("trade polling is enabled", "task.wait(1.5)" in UI)
check("inventory polling is enabled", "task.wait(5)" in UI)
check("player list totals refresh in the native UI poll", "pcall(refreshNativePlayerTotals)" in UI and "task.wait(1.5)" in UI)
check("Supreme refresh interval is 15 minutes", "task.wait(900)" in UI)
check("player profile inventory feature is documented", "GetFullInventory" in README and "cached for 30 seconds" in README and "View Profile window" in README)
check("player profile access limitation is documented", "MM2 itself returns" in README)
check("history is not presented as real", "Trade history is not persisted" in README)
check("README documents numeric totals and unresolved item handling", "player list" in README and "numeric total" in README and "mapping is required" in README)
check("inactive notifications are not presented as working toggles", 'title(sc, "Notifications", "NOT CONNECTED")' in UI and 'toggle(row(c1, "Trade requests"' not in UI and 'toggle(row(c1, "Item changes"' not in UI and 'toggle(row(c1, "Trade result"' not in UI)
check("only the connected Supreme source is shown as active", 'U.badge(c3, "SUPREME VALUES · ACTIVE", "good")' in UI and 'local strip = U.chipRow(c3)' not in UI)
check("display style matches the implemented badge UI", 'Display style: Badge (active implementation)' in UI and 'dropdown(row(c2, "Display style"' not in UI)

loader_version = re.search(r'CACHE_BUSTER\s*=\s*"\?v=([^"]+)"', LOADER)
readme_version = re.search(r'MM2_TradeHelper_LiveLoader\.lua\?v=([^")]+)', README)
check("README loadstring cache version matches loader",
      bool(loader_version and readme_version and loader_version.group(1) == readme_version.group(1)))
check("README discloses missing runtime verification", "Runtime verification" in README and "not claimed until verified in-game" in README)

failed = [name for name, ok in checks if not ok]
for name, ok in checks:
    print(f'{"PASS" if ok else "FAIL"}  {name}')
print(f"\n{len(checks) - len(failed)}/{len(checks)} source-contract checks passed")
if failed:
    sys.exit(1)
