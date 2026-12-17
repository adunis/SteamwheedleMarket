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

## Whole-week sales heatmap

Open an item in Market explorer to see Monday–Sunday rows and all 24 hour columns
at once. The grid uses **Europe/Rome**, including GMT+1 in winter and Rome's DST
transitions. Brighter squares mean more estimated units sold per observed hour.
Hover, focus or click a cell for its units, exposure hours and distinct dates.
Hatching means unobserved; a dark cell with a dot means observed but no sales.

The companion now keeps compressed, dated comparisons under
`companion/state/timeline_<house>/` for 28 days. It writes one atomic file per
snapshot and includes watched items with zero sales. These files are local data
and excluded from Git. Comparison intervals are split into Rome calendar hours;
sales are allocated proportionally across each interval, not claimed as exact
purchase times. Rates divide by watched time, avoiding a bias toward hours scanned
more frequently. Snapshot sales remain inferred rather than confirmed purchases.

Older 24-hour profiles remain visible below the grid and may supply an all-days
peak. They are never fabricated into weekday cells. The weekly grid starts filling
on the updated companion's next comparison. A three-hour peak needs at least one
watched hour in each cell; until every cell in that window has observations on two
distinct dates, it is labelled an early observation. Unwatched periods cannot be
compared. Stale data is identified after six hours.

Timeline checks: `node tests/test_sales_timeline.js` (from dashboard),
`python -m unittest discover -s tests`, and `companion/tests/run.ps1` from the addon
root. Tests cover missing vs zero, Rome midnight/week boundaries, DST changes,
rate/exposure conservation, legacy separation and repeated-week coverage.

### Selling-hours filter

In Market explorer, enable **Filter by selling hours**, choose a Rome-time range
(default 18:00–24:00), and set the minimum estimated units/hour (default 1).
Matches start sorted by selected-hour rate. Overnight ranges are supported.
This uses the companion’s existing item-specific hourly profile across all weekdays,
after its existing likely-repost/expiry exclusions; it does not exclude your own
activity by identity. Every selected hour needs at least 30 weighted minutes observed.
The rate averages the individual clock-hour rates equally; watched hours show the
weighted evidence, not the length of one evening. Unknown items are excluded.
Older undated buckets use Rome’s current offset and cannot distinguish historical DST.
The filter is unavailable for In game only. Market demand is not your sale probability.

### In-game sales timing

The companion also exports the last 28 days of dated comparisons to
`SteamwheedleMarket_Data/Data.lua`. In WoW, `/reload`, then click **Sales timing**
in the auction-house title bar or the Market tab, or type `/swmtime`.
Enter inclusive Rome dates (`YYYY-MM-DD`; blank means all retained dates),
start/end hours (`18` to `24` for the evening), optional weekday, and minimum
estimated units/hour. Click **Apply filters**. Select a ranked item to see all
168 weekday/hour cells and the busiest supported three-hour window.

The grid uses the selected date limits, always displaying the entire week;
the item ranking additionally uses the chosen hours and weekday. Each selected
clock hour needs at least 30 observed minutes. Rates average the clock-hour
rates equally. Peak windows need at least one watched hour in each cell;
repeat evidence requires at least two distinct dates per cell. Empty cells
are unknown; dots mean observed zero sales. With little dated history,
shorter hour ranges may be necessary. Historical aggregate hourly totals are
not assigned invented dates. These are companion market estimates, not
confirmed sales; own-auction exclusions remain unimplemented.

Export schema `house.timing`: `v=1`, `zone="Europe/Rome"`, `latest` UTC seconds,
`slots` containing `YYYYMMDD:weekday(1=Mon):hour:watchedHours:unitFraction;`,
and `items[id]` containing `slotIndex:inferredUnits;`. Shared slot definitions
avoid repeating dates for every item. Missing item records mean unobserved;
zero records preserve observation coverage. UTC intervals split at hour
boundaries before conversion with Windows' Rome timezone rules, preserving
spring's missing hour and autumn's repeated hour. Only matched houses are
exported when house mappings exist. WoW loads new exports only at login/reload.

Validation: `companion/tests/run.ps1`, `python -m unittest discover -s tests`
(the Lua tests require `lupa` and execute Lua 5.1). UI tests use mocked WoW
widgets; final in-client appearance must be checked in WoW.

### Cautious crafting recommendations

The in-game batch planner uses a one-day inventory target: 20% of estimated daily
market sales, halved for listing refresh of at least 100%/day, and halved again
when current listed supply covers at least two days of demand. This is a chosen
planning policy, not an observed personal sales share or guaranteed sale rate.
Saved account bags, bank, mail and warband stock are subtracted, along with
unexpired auction rows recorded within 30 minutes at the selected house (IDs
deduplicated). Older auction records are excluded and flagged. Keep inventory
and My auctions current; saved stock can be incomplete or stale.

Only whole crafts fitting the remaining unit allowance are considered; there
is no forced one-craft minimum. Profit, material-depth and cooldown limits still
apply. Zero due to the stock cap is distinguished from unprofitable production.
The post cap is the unit target less recently recorded listings; sell existing
stock first, then recalculate. Budget affordability remains shown separately.

Crafting hover/details use item-specific Rome selling windows: dated weekday
peaks when supported, otherwise the older all-weekdays hourly profile in Rome's
current offset. No whole-house fallback. Data older than six hours is marked
stale. Repost guidance is an undercut-check interval, not an instruction to
cancel on every check; the Details tooltip shows the potential deposit cost.
