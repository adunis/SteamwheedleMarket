# Steamwheedle Market

A personal, modified copy of **GoldCraftForever** by **zlee** for WoW Forever
(https://www.curseforge.com/ , project 1808068), shared here with the author's permission.
GoldCraftForever's own `LICENSE` and `NOTICE` apply and are kept unchanged; the official
version is on CurseForge.

Local changes are marked `LOCAL MODIFICATION` in the code: bag window fixes and a "Vanilla UI"
button, a large resizable profession window, profit dots at max skill, cooldowns in profit
numbers and live cooldown timers for all characters, a gold budget planner, Waylaid Crates and
Craftsman's Writs tabs at the auction house, and a writ & crate planner.

## Third-party parts

- `Data/WritPathData.lua` and `Market/WritInvest.lua` are adapted from **WritPath** by eekanti
  and are shared under the Creative Commons Attribution-NonCommercial-ShareAlike 4.0 license
  (https://creativecommons.org/licenses/by-nc-sa/4.0/).
- The disenchant odds table in `Disenchant/Disenchant.lua` is adapted from Disenchantry (MIT
  License, see `NOTICE`).

## Blizzard's hourly auction data (companion)

`companion\SteamwheedleMarketData.exe` runs in the system tray and starts with Windows. Every hour
it downloads Blizzard's snapshot of the WoW Forever auction houses (Battle.net Game Data API),
compares it auction by auction with the last one to see what really sold (reposts, cancels and
expiries don't count), and writes the `SteamwheedleMarket_Data` addon that Steamwheedle reads at
login or /reload: prices, sales speed with how reliable it is, and the busiest hours to repost.

Put your Battle.net API client in `companion\settings.ini` (never committed):

```
[api]
client_id = ...
secret = ...
region = eu
ruleset = 15
```

Rebuild the exe with `companion\src\build.bat` if you change the source. In game, `/swm blizz`
shows which Blizzard auction house was matched to each of yours.

## Install

Download the ZIP attached to the [latest releases](https://github.com/adunis/SteamwheedleMarket/releases)
(use the **SteamwheedleMarket-…zip** asset, not GitHub's source archive).
Extract it into `World of Warcraft\_forever_\Interface\AddOns` so that
`AddOns\SteamwheedleMarket\SteamwheedleMarket.toc` exists, then restart WoW.
For updates, replace addon files and keep your own `companion/settings.ini`.
The ZIP includes the optional companion and dashboard; it contains no scans or API keys.
Beta releases need in-game testing, especially item use in the custom bags.


Copy this folder to `World of Warcraft\_forever_\Interface\AddOns\SteamwheedleMarket`.

## Local auction dashboard and competition tracking

Open `dashboard/Open Dashboard.cmd` after installing the addon to browse in-game
scans and hourly companion data at http://127.0.0.1:8765 (Python 3 required).
See [dashboard instructions](dashboard/README.md) for refreshing game snapshots,
source selection and the calculation definitions.

The companion now tracks newly seen listings/reposts per hour, competitive
arrivals and listing refresh pressure over 24 hours. Refresh pressure compares
new listings with total auction listings; stock days adds estimated buyer demand.
These are observed market indicators, not a probability that your auction sells.

The addon exports My auctions and exact crafting calculations for browser viewing
on the next reload/logout. The browser remains read-only. Runtime downloads,
account SavedVariables and Battle.net credentials are not committed.

Repost planning also shows learned 24h deposits and editable cancellation-cost
scenarios, including profit remaining after lost deposits. Unknown deposits are
not treated as zero.

### Companion memory

The companion processes one house at a time and releases its data before sleeping.
History remains on disk; exports are written one house at a time. `state/part_*`
files cache the two independently updated feeds so unchanged responses and restarts
cannot drop half a snapshot. The first run after upgrading downloads both feeds
once to initialize these caches. This trades extra disk reads and cache space for
lower idle RAM. Memory can still rise temporarily during downloads and exports.
The log records managed memory when each collection round finishes.

### Bags during combat

Steamwheedle uses Blizzard's bags during combat. Normal bag keys and Blizzard's
item buttons remain in charge; the custom window returns after combat, matching
whether the native bags were left open or closed. The switch is prepared through
secure visibility drivers before combat, without reparenting frames during a fight.
Reload outside combat after updating. Sorting and relayout of the custom bags wait
until combat ends. A reload during combat defers custom bag installation until safe.
Manual Vanilla UI mode stays enabled until you switch it off yourself.
