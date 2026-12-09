-- GoldCraftForever: version history, shown in-game under "What's new" (newest first).
-- Only the newest 10 versions are kept (tools/trim_changelog.py runs on every release).
-- CHANGELOG.md is generated from this list.
local _, ns = ...

ns.CHANGELOG = {
    { version = "0.30.0-beta.2", date = "2026-12-09", changes = {
        "Companion memory: process and unload one auction house at a time; stream the data addon export and release temporary data before sleeping.",
        "Cache both auction feeds on disk so staggered updates, unchanged downloads and restarts preserve complete comparisons. Existing history is retained.",
    } },
    { version = "0.30.0-beta.1", date = "2026-12-09", changes = {
        "Custom bags: use a secure right-click action for consumables and equipment. Possible fix for blocked bait use; live testing still needed.",
        "Crafting: conservative stock-aware batch limits and item-specific Rome selling windows, with clearer tooltips and direct Sales timing links.",
        "Downloadable release ZIP includes the addon folder, companion and local dashboard. No personal data or API credentials included.",
    } },
    { version = "0.29.0", date = "2026-11-26", changes = {
        "Gold goal planner: Home › Goal planner (or /swm target 500g): type how much gold you want on your account. It shows how to get there (sell what you hold, then today's plan each day) and about how many days it takes, as a range, from what's been measured: your real net gold a day and how much of your plans you finish.",
        "Buy-up-to prices: the shopping list has an Up to column: the most each material is still worth paying before a queued craft stops keeping its margin. Red when today's price is already over it. The shopping run and the tracker show it too.",
        "Weak prices are flagged: verdicts, the recipe page's sale line and tooltips say when the price behind them is weak: only a few listed, nobody seen buying it, far from its usual price, an old scan, or shared by just one player.",
        "No more lone overpriced listings: when GoldCraftForever values things (your bags, your worth, recipe sale prices, verdicts), an auction price counts at most 1.6x the item's usual price. Posting prices are unchanged.",
        "Shared prices say where they're from: tooltips show \"shared by 3 players today\" instead of just \"from the GoldCraft Companion\".",
        "Sells a day is more careful: it needs at least 2 hours of compared scans (was 1), since an hour stretched to a day was often far off.",
        "Price API version 2: GetPriceSource (your scan, a friend, a search, or shared) and IsPriceWeak, for other addons. See API.md.",
        "Search prices shared: with GoldCraft Companion 0.5.0, prices from your auction house searches are shared too when they're newer than your last full scan.",
    } },
    { version = "0.28.6", date = "2026-11-26", changes = {
        "Shared scans count in the scan bar: the bar at the bottom and the mini window showed \"never\" for a house only the GoldCraft Companion had prices for, even though those prices were in use. They now show the age of the newest scan you have, marked (shared) when it came from the Companion.",
        "Fix: Gold + items you hold could jump by hundreds of gold from one cheap item with a lone overpriced listing (for example 4 listed at 50g and nobody buying). Items now count at most their usual price, and a thin listing that doesn't sell counts only what a vendor pays. Today's point corrects itself; earlier days keep what was recorded then.",
    } },
    { version = "0.28.5", date = "2026-11-26", changes = {
        "Fix: a blank profession with \"Skill 0/0\" could show among your professions. The game sometimes hands over a nameless profession while loading; it's no longer saved, and the one already saved is removed at login. Copy debug info lists anything ignored this way.",
    } },
    { version = "0.28.4", date = "2026-11-26", changes = {
        "GoldCraftForever's bag window no longer opens by itself at the auction house while the sell panel is on (it lists your bags already). Your bag key still opens it.",
        "Tracker: items you buy at the auction house count as soon as you buy them, not when the mail arrives. Hovering an item shows where you have it (bags, bank, mail, and on which character), and a small icon says whether the auction house or a vendor sells it for less.",
    } },
    { version = "0.28.3", date = "2026-11-26", changes = {
        "Bargain rules: watch whole groups of items, like any Trade Goods 30% under their usual price, or rare or better items under 50s, at one house or all of yours. Checked after every scan; matches are listed in Market > Bargains, the best one shows in Home's Ideas, and you get one chat line. Set them up with the Bargain rules button in Market > Bargains, or /swm bargains.",
    } },
    { version = "0.28.2", date = "2026-11-26", changes = {
        "Sell panel beside the auction house: what in your bags is worth selling there (SELL, HOLD, CRAFT, PLAN, VENDOR), the price to post at, and what you'd keep after the cut and the deposit you'd likely lose. Click an item to put it in the game's sell panel; you press Post. It opens with the auction house (a Sell panel button reopens it; Settings > Selling to turn it off).",
        "Fix: posting (the sell panel, Today's plan) said an item wasn't in your bags when it was in a reagent bag.",
    } },
    { version = "0.28.1", date = "2026-11-26", changes = {
        "At profession trainers, hovering a recipe shows what crafting it costs, what it sells for after the cut, the profit, how many sell a day and which of your characters know it, before you pay to learn it (Settings > Tooltips to turn off).",
        "Other addons can now show GoldCraftForever's prices, usual prices and sales a day (addon authors: see API.md in the addon folder).",
    } },
    { version = "0.28.0", date = "2026-11-26", changes = {
        "Searching the auction house now updates prices: whenever the auction house shows an item's listings (your own search, My auctions' undercut checks, the shopping run), GoldCraftForever prices it at that house right away, without waiting for the next full scan. Tooltips say \"from a search\".",
        "Refresh prices: a button on each recipe page and on the Shopping tab searches the item and its materials (or everything you still need to buy) at the auction house you're at, about a second per item.",
        "A coin clink when a full scan finishes (Settings > Selling to turn it off).",
    } },
    { version = "0.27.2", date = "2026-11-25", changes = {
        "Home's auction house list shows the freshest prices you have for each house, your own scan or the GoldCraft Companion's, and its tooltip says how many players shared prices there today and this week.",
        "Players without the GoldCraft Companion get one tip in chat about it, and the auction house tooltip mentions it when a house's prices are getting old. The Companion no longer needs an account to share and get prices.",
    } },
    { version = "0.27.1", date = "2026-11-25", changes = {
        "If you use the GoldCraft Companion and a newer Companion is out, GoldCraftForever says so once in chat at login, with where to get it. Companion 0.3.2 and newer can also update itself when you click Update (it always asks first, unless you turn on installing updates automatically).",
    } },
}
