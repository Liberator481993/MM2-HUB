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
    "GetInventory", "GetTrade", "SetFairPercent", "SetValuationSystem",
    "GetStatus", "SelfTest", "Stop",
):
    check(f"engine exposes {method}", f"function Engine.{method}(" in ENGINE)

check("UTF-8 multiplication quantity is handled", 's:sub(1, 2) == "×"' in ENGINE and 's:sub(-2) == "×"' in ENGINE)
check("Chroma rarity metadata is normalized in display names", 'rarity == "chroma"' in ENGINE and 'Chroma rarity display-name normalization failed' in ENGINE)
check("quantity is bounded", "n > 1000000" in ENGINE)
check("unknown inventory items remain visible", "unknown=not value" in ENGINE)
check("duplicate inventory quantities affect totals", "tonumber(value) or 0) * quantity" in ENGINE)
check("ambiguous names are rejected", "nameMap[n] = false" in ENGINE)
check("unmatched values are not guessed", "refusing guessed values" in ENGINE)
check("partial category outages retain old values", "not parsedByCategory[oldEntry.category]" in ENGINE)
check("failed empty load does not publish", "if count == 0 then" in ENGINE and "values, byName, byImage, dbItems, dbPets = newMapped" in ENGINE)
check("incomplete trade is not verdict-labeled", "if incomplete then" in ENGINE and "НЕ ВСЕ ПРЕДМЕТЫ ОЦЕНЕНЫ" in ENGINE)

check("bridge checks non-empty replacement database", "if not dbOk or #newDB == 0 then" in UI)
check("bridge swaps database only after validation", UI.find("if not dbOk or #newDB == 0 then") < UI.find("wipe(DB); wipe(DBIndex)"))
check("UI destroy stops engine", "if LiveEngine and LiveEngine.Stop then pcall(LiveEngine.Stop) end" in UI)
check("UI destroy clears global handle", "genv.MM2TH = nil" in UI)
check("trade polling is enabled", "task.wait(1.5)" in UI)
check("inventory polling is enabled", "task.wait(5)" in UI)
check("Supreme refresh interval is 15 minutes", "task.wait(900)" in UI)
check("history is not presented as real", "Trade history is not persisted" in README)
check("inactive notifications are not presented as working toggles", 'title(sc, "Notifications", "NOT CONNECTED")' in UI and 'toggle(row(c1, "Trade requests"' not in UI and 'toggle(row(c1, "Item changes"' not in UI and 'toggle(row(c1, "Trade result"' not in UI)
check("only the connected Supreme source is shown as active", 'U.badge(c3, "SUPREME VALUES · ACTIVE", "good")' in UI and 'S.sources[name]' not in UI and 'for _, name in ipairs(SourceOrder)' not in UI)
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
