# GoldCraftForever API

Read-only access to GoldCraftForever's auction house numbers for other addons: prices for all three WoW Forever auction houses, the usual price, and **how many actually sell a day**.

## Quick start

Add GoldCraftForever to your `.toc`'s optional dependencies so it loads first:

```
## OptionalDeps: GoldCraftForever
```

```lua
local GCF = GoldCraftForeverAPI
local price = GCF and GCF.GetPrice(itemID)          -- copper, or nil
local perDay = GCF and GCF.GetSalesPerDay(itemID)   -- units a day, or nil
```

If GoldCraftForever isn't installed, `GCF` is `nil` and nothing breaks.

## Rules

- Functions are only added, never changed or removed. `GCF.Version()` returns the API version; a function marked "Added in" needs at least that version.
- Every function only reads and is cheap enough to call while drawing a tooltip or a bag slot. None of them scan, open windows, print or change saved data.
- `nil` means unknown. GoldCraftForever never returns a guess, a stale default or a made-up `0`.
- The table is read-only.

## Arguments

- `item`: an item ID (a number or a string of digits), an item link, or `"item:123"`.
- `house` (optional): `"Alliance"`, `"Horde"` or `"Neutral"`. Left out, it's the auction house the player is standing at, otherwise the one this character sells at (Settings > Selling > Home auction house).

## Functions

Version 1 has everything down to `AddPriceListener`; version 2 (GoldCraftForever 0.29.0) adds `GetPriceSource` and `IsPriceWeak`. Check `Version()` before calling a newer one.

### `GetPrice(item, house)`
What the cheapest real listing costs per unit, in copper. A few units dumped far below the rest (bait) are stepped over. Comes from the newest of: the player's last full scan, a search at the auction house since then, or the GoldCraft Companion.

### `GetListed(item, house)`
How many units are listed, in the same data as `GetPrice`. A whole number.

### `GetDataAge(item, house)`
How old `GetPrice`'s data is, in seconds.

### `GetUsualPrice(item, house)`
The usual price: the middle of the item's daily lowest prices over recent days. Needs at least 3 days of history.

### `GetSalesPerDay(item, house)`
How many sell a day at that house, measured by comparing scans (may have decimals). Capped at what's listed.

### `GetPriceSource(item, house)` (version 2)
Where `GetPrice`'s data came from: `"scan"` (the player's own full scan), `"friend"` (a friend's or the community channel's scan), `"search"` (a search at the auction house) or `"shared"` (the GoldCraft Companion's shared prices).

### `IsPriceWeak(item, house)` (version 2)
`true` when `GetPrice` is a weak guide: only a few listed, far from its usual price, an old scan, or nobody seen buying it at that house. `false` when solid, `nil` without a price.

### `AddPriceListener(listener)`
Calls `listener()` (no arguments) after prices change: a full scan, searches, or new GoldCraft Companion data. Returns `true` when added, or `false` when 20 listeners already exist. Adding the same function twice has no effect.

### `Version()`
`2` (GoldCraftForever 0.29.0 and newer), `1` before.

## API changelog
- **2** (GoldCraftForever 0.29.0): `GetPriceSource`, `IsPriceWeak`.
- **1** (GoldCraftForever 0.28.1): `GetPrice`, `GetListed`, `GetDataAge`, `GetUsualPrice`, `GetSalesPerDay`, `AddPriceListener`, `Version`.

---

GoldCraftForever by SpawnFrame · [spawnframe.dev/goldcraft](https://spawnframe.dev/goldcraft/)
