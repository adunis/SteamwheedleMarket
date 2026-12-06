# Steamwheedle auction desk

Double-click **Open Dashboard.cmd**. Requires Python 3; no extra packages.
The dashboard opens at http://127.0.0.1:8765 and reads the adjacent addon,
companion data addon, companion snapshot files and WoW account SavedVariables.
Keep its local server running while using the page. Stop it with Ctrl+C.
If the server is already running, open the URL directly.

The page has searchable/sortable market and crafting tables, per-item price history,
both price sources, auction listings, sales rates, own sale times, listing arrival
rates, 24-hour listing refresh pressure, saved auctions, mail ledger and posts.
Filtered tables can be exported to CSV. It checks files again every minute.

Choose your account and in-game market. The companion house defaults to the addon's
saved match; unmatched markets need an explicit house selection. “Combined” uses
the newer price and the companion sales rate after 12 watched hours; in-game sales
are used otherwise when enough observations exist. The existing addon sales cap
is retained and identified in item details. Friend/community pooled estimates and
other pricing addons are not included in the browser's fallback calculations.

WoW only writes SavedVariables on reload/logout. To populate My auctions and exact
crafting calculations, load this addon update with `/reload`, open the auction
house and Check prices, then `/reload` again. `/swmweb` prepares a crafting snapshot
manually; follow it with `/reload` to save. Snapshot ages are shown everywhere.
Browser crafting estimates use market prices for materials and the house cut.
Recipe details separately show the saved in-game calculation, which may choose
vendors, crafted subcomponents and other sources. Nothing is posted/cancelled here.

## Competition measurements

- **New listings/reposts per hour:** newly seen auction IDs / hours watched.
  Counts postings, not stack units. Includes reposts and your own posts. Listings
  appearing and disappearing between hourly downloads are not observed.
- **Competitive arrivals:** the subset priced at/below the previous minimum.
- **Refresh / 24h:** new postings per hour × 24 / current auction listing count.
  100% means a day's observed arrivals equal the number of listings currently up.
  It is listing churn, not a probability that your item sells.
- **Stock days:** listed item units / estimated units sold per day. Low refresh
  pressure can still accompany very low buyer demand; read these together.
- **Check/repost:** watched hours / intervals containing competitive arrivals.
  Requires 12h, 6 comparisons and 3 occupied intervals; estimates never claim
  precision finer than the snapshots. Stale competition data is withheld after 6h.

Old competition records retain their original history. Listing counts use their
own exposure clock so hours collected before that feature do not dilute the rate.

The server binds only to localhost, serves an explicit file/API allowlist, and
parses Lua literal tables without running Lua. No credentials or companion settings
are read or served. Personal SavedVariables and downloaded data must not be added
to source control.

Run checks with `python -m unittest discover -s tests` and `node --check app.js`.

## Deposit-aware repost scenarios

Market and crafting views show the 24-hour deposit per unit. Recorded game quotes
win; otherwise a known vendor sell value supplies an explicitly marked estimate.
A known zero vendor sell value uses the requested 1c fallback. Missing vendor data
stays unknown. The addon now saves vendor sell values when it learns them.

Item and recipe details have an editable scenario: deposit, hours between checks,
units and before-deposit profit margin. A four-hour example has five cancellations
strictly before the end of 24 hours: `ceil(24 / interval) - 1`. Lost deposits are
that count × deposit × units. The final posting's deposit is assumed refunded on
sale. If it expires instead, another deposit is lost. Quantity scaling is only an
estimate; use the game's stack quote for an exact cost. Extra cancellation fees
are not included. Cheap deposits may encourage competitors to repost, but observed
arrival rates, not deposit price, determine the displayed competition measurements.
