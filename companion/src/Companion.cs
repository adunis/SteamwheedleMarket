// Steamwheedle Market Data companion
//
// LOCAL MODIFICATION (personal copy, 2026-12-05; not part of the official GoldCraftForever).
// Runs in the system tray and keeps going: every hour Blizzard publishes a snapshot of every
// WoW Forever auction house (Battle.net Game Data API, namespace dynamic-forever-<region>,
// /data/wow/ruleset/<id>/auctions/...). This downloads each new snapshot, compares it with the
// previous one auction by auction (each auction has its own ID) and works out what really sold:
//   * an auction that got smaller sold the difference
//   * an auction that vanished sold, unless
//       - it had under 2 hours left (it may have expired),
//       - a new auction with the same item, price and amount appeared (a cancel and repost: on
//         Forever the newest listing at a price sells first, so everyone reposts), or
//       - cheaper ones of the same item are still listed (buyers take the cheapest first, so it
//         was cancelled)
// It writes prices and sales into a small data addon, SteamwheedleMarket_Data, which Steamwheedle
// Market reads at login or /reload (Market/BlizzData.lua). Keys: settings.ini next to the exe.
//
// Build with build.bat (the C# compiler that ships with Windows). Written for C# 5.

using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

namespace SteamwheedleCompanion
{
    // ------------------------------------------------------------------ settings

    class Settings
    {
        public string ClientId = "", Secret = "", Region = "eu";
        public int Ruleset = 15;
        public bool Autostart = true;
        public string Path = "";

        public static Settings Load(string path)
        {
            var s = new Settings { Path = path };
            if (!File.Exists(path)) return s;
            foreach (var raw in File.ReadAllLines(path))
            {
                string line = raw.Trim();
                if (line.Length == 0 || line.StartsWith("#") || line.StartsWith(";") || line.StartsWith("[")) continue;
                int eq = line.IndexOf('=');
                if (eq < 0) continue;
                string key = line.Substring(0, eq).Trim().ToLowerInvariant();
                string val = line.Substring(eq + 1).Trim();
                if (key == "client_id") s.ClientId = val;
                else if (key == "secret") s.Secret = val;
                else if (key == "region" && val.Length > 0) s.Region = val.ToLowerInvariant();
                else if (key == "ruleset") { int r; if (int.TryParse(val, out r)) s.Ruleset = r; }
                else if (key == "autostart") s.Autostart = !(val == "0" || val.ToLowerInvariant() == "false" || val.ToLowerInvariant() == "no");
            }
            return s;
        }
    }

    // ------------------------------------------------------------------ Battle.net API

    class Api
    {
        readonly Settings set;
        string token;
        DateTime tokenUntil = DateTime.MinValue;
        readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue, RecursionLimit = 64 };

        public Api(Settings s) { set = s; }

        string Ns { get { return "dynamic-forever-" + set.Region; } }
        string Host { get { return "https://" + set.Region + ".api.blizzard.com"; } }

        void Token()
        {
            if (token != null && DateTime.UtcNow < tokenUntil) return;
            var req = (HttpWebRequest)WebRequest.Create("https://oauth.battle.net/token");
            req.Method = "POST";
            req.ContentType = "application/x-www-form-urlencoded";
            req.Timeout = 30000;
            string basic = Convert.ToBase64String(Encoding.ASCII.GetBytes(set.ClientId + ":" + set.Secret));
            req.Headers["Authorization"] = "Basic " + basic;
            byte[] body = Encoding.ASCII.GetBytes("grant_type=client_credentials");
            using (var st = req.GetRequestStream()) st.Write(body, 0, body.Length);
            using (var resp = (HttpWebResponse)req.GetResponse())
            using (var rd = new StreamReader(resp.GetResponseStream()))
            {
                var d = json.DeserializeObject(rd.ReadToEnd()) as Dictionary<string, object>;
                if (d == null || !d.ContainsKey("access_token")) throw new Exception("no access token in the answer");
                token = (string)d["access_token"];
                int secs = d.ContainsKey("expires_in") ? Convert.ToInt32(d["expires_in"]) : 3600;
                tokenUntil = DateTime.UtcNow.AddSeconds(Math.Max(60, secs - 300));
            }
        }

        // GET a path; null when it hasn't changed since `since` (304). lastModified: the snapshot's time.
        public virtual object Get(string path, DateTime since, out DateTime lastModified)
        {
            Token();
            string url = Host + path + (path.Contains("?") ? "&" : "?") + "namespace=" + Ns + "&locale=en_GB";
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Headers["Authorization"] = "Bearer " + token;
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            req.Timeout = 120000;
            req.ReadWriteTimeout = 120000;
            if (since > DateTime.MinValue) req.IfModifiedSince = since;
            lastModified = DateTime.MinValue;
            try
            {
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var rd = new StreamReader(resp.GetResponseStream()))
                {
                    lastModified = resp.LastModified.ToUniversalTime();
                    return json.DeserializeObject(rd.ReadToEnd());
                }
            }
            catch (WebException ex)
            {
                var r = ex.Response as HttpWebResponse;
                if (r != null && r.StatusCode == HttpStatusCode.NotModified) { lastModified = since; return null; }
                if (r != null && r.StatusCode == HttpStatusCode.Unauthorized) token = null;
                throw;
            }
        }

        public string HousesPath { get { return "/data/wow/ruleset/" + set.Ruleset + "/auctions/"; } }
        public string HousePath(int id) { return "/data/wow/ruleset/" + set.Ruleset + "/auctions/" + id; }
        public string CommoditiesPath(int id) { return "/data/wow/ruleset/" + set.Ruleset + "/auctions/" + id + "/commodities"; }
    }

    // ------------------------------------------------------------------ one house

    struct Listing
    {
        public int Item, Qty;
        public long Unit;
        public byte Left;   // 0 SHORT (<30m), 1 MEDIUM (30m-2h), 2 LONG (2-12h), 3 VERY_LONG (12-48h)
    }

    class House
    {
        public int Id;
        public string Name = "", Faction = "";
        public DateTime AuctionsT = DateTime.MinValue, CommoditiesT = DateTime.MinValue;
        public long SnapT;                                    // unix time of the snapshot in `Now`
        public Dictionary<long, Listing> Now = new Dictionary<long, Listing>();
        public Dictionary<long, Listing> Auctions = new Dictionary<long, Listing>(), Commodities = new Dictionary<long, Listing>();
        // item -> day -> { hours watched, units sold }
        public Dictionary<int, Dictionary<int, double[]>> Stats = new Dictionary<int, Dictionary<int, double[]>>();
        // by hour of the day (UTC): item -> [24 hours watched, 24 units sold]; All = the whole house.
        // Older days fade (x 6/7 at each new day), so it follows the last week or two.
        public Dictionary<int, double[]> Hours = new Dictionary<int, double[]>();
        public double[] All = new double[48];
        public int FadeDay;
        // prices: item -> [24 x sum of the lowest price at that hour of the day (UTC), 24 x how many],
        // fading like Hours; and item -> day -> { sum of lowest prices, snapshots } for the usual price
        public Dictionary<int, double[]> PriceHours = new Dictionary<int, double[]>();
        public Dictionary<int, Dictionary<int, double[]>> Daily = new Dictionary<int, Dictionary<int, double[]>>();
        public int PriceFadeDay;
        // Per item/day: hours observed, intervals with new competitive auction IDs, comparisons, latest time.
        public Dictionary<int, Dictionary<int, double[]>> Competition = new Dictionary<int, Dictionary<int, double[]>>();
        public bool Empty, RequiresCommodities;
    }

    // ------------------------------------------------------------------ the work

    class Collector
    {
        public readonly string Dir, AddOns, State, DataDir;
        public Settings Set;
        readonly Api api;
        public readonly Dictionary<int, House> Houses = new Dictionary<int, House>();
        public string Status = "starting";
        public DateTime LastUpdate = DateTime.MinValue;
        const int KeepDays = 7;

        public Collector(string dir, Api source = null)
        {
            Dir = dir;
            AddOns = System.IO.Path.GetFullPath(System.IO.Path.Combine(dir, "..", ".."));
            State = System.IO.Path.Combine(dir, "state");
            DataDir = System.IO.Path.Combine(AddOns, "SteamwheedleMarket_Data");
            Directory.CreateDirectory(State);
            Set = Settings.Load(System.IO.Path.Combine(dir, "settings.ini"));
            api = source ?? new Api(Set);
        }

        public void Log(string msg)
        {
            try
            {
                string path = System.IO.Path.Combine(Dir, "log.txt");
                var fi = new FileInfo(path);
                if (fi.Exists && fi.Length > 1000000) File.Delete(path);
                File.AppendAllText(path, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + msg + Environment.NewLine);
            }
            catch { }
        }

        static readonly char[] SP = { ' ' };
        static long Unix(DateTime utc) { return (long)(utc - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalSeconds; }
        static int Day(long unix) { return (int)(unix / 86400); }

        static byte LeftCode(object v)
        {
            string s = v as string ?? "";
            if (s == "SHORT") return 0;
            if (s == "MEDIUM") return 1;
            if (s == "LONG") return 2;
            return 3;
        }

        static string FactionOf(string name)
        {
            string n = (name ?? "").ToLowerInvariant();
            if (n.Contains("alliance")) return "Alliance";
            if (n.Contains("horde")) return "Horde";
            return "Neutral";
        }

        static Dictionary<long, Listing> ParseList(object root, bool commodities)
        {
            var outd = new Dictionary<long, Listing>();
            var d = root as Dictionary<string, object>;
            if (d == null || !d.ContainsKey("auctions")) return outd;
            var arr = d["auctions"] as object[];
            if (arr == null) return outd;
            foreach (var o in arr)
            {
                var a = o as Dictionary<string, object>;
                if (a == null) continue;
                try
                {
                    long id = Convert.ToInt64(a["id"]);
                    var item = a["item"] as Dictionary<string, object>;
                    if (item == null) continue;
                    int itemId = Convert.ToInt32(item["id"]);
                    int qty = a.ContainsKey("quantity") ? Convert.ToInt32(a["quantity"]) : 1;
                    if (qty <= 0) continue;
                    long unit;
                    if (commodities || a.ContainsKey("unit_price")) unit = Convert.ToInt64(a["unit_price"]);
                    else if (a.ContainsKey("buyout")) unit = Convert.ToInt64(a["buyout"]) / qty;
                    else continue;   // bid only: no price to compare
                    if (unit <= 0) continue;
                    outd[id] = new Listing { Item = itemId, Qty = qty, Unit = unit, Left = LeftCode(a.ContainsKey("time_left") ? a["time_left"] : null) };
                }
                catch { }
            }
            return outd;
        }

        // Count occupied intervals, not stacks: a batch of 200 postings is one observed arrival interval.
        // Reposts count as competition. Auction IDs have no owner, so own postings cannot be excluded.
        internal static void NoteCompetition(House h, Dictionary<long, Listing> prev, Dictionary<long, Listing> cur, long curT, double gap)
        {
            var floor = new Dictionary<int, long>();
            foreach (var l in prev.Values)
            {
                long m;
                if (l.Unit > 0 && (!floor.TryGetValue(l.Item, out m) || l.Unit < m)) floor[l.Item] = l.Unit;
            }
            var hit = new HashSet<int>();
            var arrivals = new Dictionary<int, double[]>();
            foreach (var kv in cur)
            {
                long m;
                if (!prev.ContainsKey(kv.Key) && kv.Value.Unit > 0)
                {
                    double[] a;
                    if (!arrivals.TryGetValue(kv.Value.Item, out a)) { a = new double[3]; arrivals[kv.Value.Item] = a; }
                    a[0]++; a[2] += kv.Value.Qty;
                    if (floor.TryGetValue(kv.Value.Item, out m) && kv.Value.Unit <= m) { hit.Add(kv.Value.Item); a[1]++; }
                }
            }
            int day = Day(curT);
            foreach (int item in floor.Keys)
            {
                Dictionary<int, double[]> days;
                if (!h.Competition.TryGetValue(item, out days)) { days = new Dictionary<int, double[]>(); h.Competition[item] = days; }
                foreach (int old in days.Keys.Where(d => d <= day - KeepDays).ToList()) days.Remove(old);
                double[] b;
                if (!days.TryGetValue(day, out b)) { b = new double[8]; days[day] = b; }
                b[0] += gap; b[1] += hit.Contains(item) ? 1 : 0; b[2]++; b[3] = curT;
                double[] a;
                if (arrivals.TryGetValue(item, out a)) { b[4] += a[0]; b[5] += a[1]; b[6] += a[2]; }
                b[7] += gap; // separate exposure: older records did not track listing counts
            }
        }

        // ---------- what sold between two snapshots
        void Compare(House h, Dictionary<long, Listing> prev, Dictionary<long, Listing> cur, long prevT, long curT)
        {
            double gap = (curT - prevT) / 3600.0;
            if (gap < 0.15 || gap > 3.0) { Log(h.Name + " " + h.Id + ": gap of " + gap.ToString("0.0") + "h, not compared"); return; }
            NoteCompetition(h, prev, cur, curT, gap);
            var newMin = new Dictionary<int, long>();
            var fresh = new Dictionary<string, int>();   // new auctions by item:price:amount
            foreach (var kv in cur)
            {
                var l = kv.Value;
                long m;
                if (!newMin.TryGetValue(l.Item, out m) || l.Unit < m) newMin[l.Item] = l.Unit;
                if (!prev.ContainsKey(kv.Key))
                {
                    string k = l.Item + ":" + l.Unit + ":" + l.Qty;
                    int c; fresh.TryGetValue(k, out c); fresh[k] = c + 1;
                }
            }
            var sold = new Dictionary<int, double>();
            var watched = new HashSet<int>();
            int reposts = 0, cancels = 0, expiring = 0;
            foreach (var kv in prev)
            {
                var p = kv.Value;
                watched.Add(p.Item);
                Listing c;
                double n = 0;
                if (cur.TryGetValue(kv.Key, out c)) { if (c.Qty < p.Qty) n = p.Qty - c.Qty; }
                else
                {
                    string k = p.Item + ":" + p.Unit + ":" + p.Qty;
                    int f;
                    long m;
                    if (p.Left <= 1) expiring++;
                    else if (fresh.TryGetValue(k, out f) && f > 0) { fresh[k] = f - 1; reposts++; }
                    else if (newMin.TryGetValue(p.Item, out m) && p.Unit > m) cancels++;
                    else n = p.Qty;
                }
                if (n > 0) { double s; sold.TryGetValue(p.Item, out s); sold[p.Item] = s + n; }
            }
            int day = Day(curT);
            int hod = (int)(((prevT + curT) / 2 % 86400) / 3600);
            if (h.FadeDay != day)
            {
                if (h.FadeDay > 0)
                {
                    double f = Math.Pow(6.0 / 7.0, Math.Min(7, day - h.FadeDay));
                    foreach (var arr in h.Hours.Values) for (int i = 0; i < 48; i++) arr[i] *= f;
                    for (int i = 0; i < 48; i++) h.All[i] *= f;
                }
                h.FadeDay = day;
            }
            double total = 0;
            foreach (int item in watched)
            {
                Dictionary<int, double[]> days;
                if (!h.Stats.TryGetValue(item, out days)) { days = new Dictionary<int, double[]>(); h.Stats[item] = days; }
                double[] b;
                if (!days.TryGetValue(day, out b)) { b = new double[2]; days[day] = b; }
                double s; sold.TryGetValue(item, out s);
                b[0] += gap; b[1] += s; total += s;
                double[] hr;
                if (!h.Hours.TryGetValue(item, out hr)) { hr = new double[48]; h.Hours[item] = hr; }
                hr[hod] += gap; hr[24 + hod] += s;
            }
            h.All[hod] += gap; h.All[24 + hod] += total;
            // Preserve the dated comparison for weekday/hour analysis in the local dashboard.
            // Do not infer this link from the old daily totals or hour-of-day aggregates.
            try { WriteSalesTimeline(h, prevT, curT, watched, sold); }
            catch (Exception ex) { Log("sales timeline " + h.Id + ": " + ex.Message); }
            Log(string.Format(CultureInfo.InvariantCulture, "{0} {1}: {2:0.0}h compared, {3:0} units sold over {4} items ({5} reposts, {6} cancels, {7} may have expired skipped)",
                h.Name, h.Id, gap, total, sold.Count, reposts, cancels, expiring));
        }

        // ---------- prices by hour of the day, and by day (for "when to buy" and "usual price")
        internal void WriteSalesTimeline(House h, long prevT, long curT, HashSet<int> watched, Dictionary<int, double> sold)
        {
            if (curT <= prevT || curT - prevT > 10800) return;
            string dir = System.IO.Path.Combine(State, "timeline_" + h.Id);
            Directory.CreateDirectory(dir);
            string target = System.IO.Path.Combine(dir, curT.ToString(CultureInfo.InvariantCulture) + ".gz");
            // One immutable file per comparison; retries cannot duplicate the same snapshot.
            if (!File.Exists(target))
            {
                string tmp = target + ".tmp";
                using (var stream = File.Create(tmp))
                using (var zip = new System.IO.Compression.GZipStream(stream, System.IO.Compression.CompressionMode.Compress))
                using (var writer = new StreamWriter(zip, new UTF8Encoding(false)))
                {
                    writer.WriteLine("v1 " + prevT + " " + curT);
                    foreach (int item in watched.OrderBy(x => x))
                    {
                        double units; sold.TryGetValue(item, out units);
                        writer.WriteLine(item.ToString(CultureInfo.InvariantCulture) + " " + units.ToString("0.###", CultureInfo.InvariantCulture));
                    }
                }
                File.Move(tmp, target);
            }
            long cutoff = curT - 28L * 86400;
            foreach (string file in Directory.GetFiles(dir, "*.gz"))
            {
                long stamp;
                if (long.TryParse(System.IO.Path.GetFileNameWithoutExtension(file), out stamp) && stamp < cutoff) File.Delete(file);
            }
        }

        void NotePrices(House h, Dictionary<long, Listing> cur, long curT)
        {
            int day = Day(curT);
            int hod = (int)((curT % 86400) / 3600);
            if (h.PriceFadeDay != day)
            {
                if (h.PriceFadeDay > 0)
                {
                    double f = Math.Pow(6.0 / 7.0, Math.Min(7, day - h.PriceFadeDay));
                    foreach (var arr in h.PriceHours.Values) for (int i = 0; i < 48; i++) arr[i] *= f;
                }
                h.PriceFadeDay = day;
                // the usual price looks back 14 days
                foreach (var d in h.Daily.Values)
                {
                    var old = d.Keys.Where(k => k <= day - 14).ToList();
                    foreach (var k in old) d.Remove(k);
                }
            }
            var min = new Dictionary<int, long>();
            foreach (var l in cur.Values)
            {
                long m;
                if (!min.TryGetValue(l.Item, out m) || l.Unit < m) min[l.Item] = l.Unit;
            }
            foreach (var kv in min)
            {
                double[] ph;
                if (!h.PriceHours.TryGetValue(kv.Key, out ph)) { ph = new double[48]; h.PriceHours[kv.Key] = ph; }
                ph[hod] += kv.Value; ph[24 + hod] += 1;
                Dictionary<int, double[]> days;
                if (!h.Daily.TryGetValue(kv.Key, out days)) { days = new Dictionary<int, double[]>(); h.Daily[kv.Key] = days; }
                double[] b;
                if (!days.TryGetValue(day, out b)) { b = new double[2]; days[day] = b; }
                b[0] += kv.Value; b[1] += 1;
            }
        }

        // "cheapest hour:% under the average:dearest hour:% over" (UTC hours), or null when it doesn't vary
        // enough or there isn't enough data (18+ hours of the day seen, 36+ snapshots)
        static string BuyTime(double[] ph)
        {
            double n = 0; int hoursSeen = 0;
            var avg = new double[24];
            for (int i = 0; i < 24; i++)
            {
                n += ph[24 + i];
                if (ph[24 + i] >= 0.8) { avg[i] = ph[i] / ph[24 + i]; hoursSeen++; } else avg[i] = -1;
            }
            if (hoursSeen < 18 || n < 36) return null;
            double mean = 0; int k = 0;
            for (int i = 0; i < 24; i++) if (avg[i] > 0) { mean += avg[i]; k++; }
            mean /= k;
            if (mean <= 0) return null;
            int lo = -1, hi = -1;
            for (int i = 0; i < 24; i++)
            {
                if (avg[i] <= 0) continue;
                if (lo < 0 || avg[i] < avg[lo]) lo = i;
                if (hi < 0 || avg[i] > avg[hi]) hi = i;
            }
            double below = (mean - avg[lo]) / mean, above = (avg[hi] - mean) / mean;
            if (below < 0.04 && above < 0.04) return null;
            return lo + ":" + Math.Round(below * 100) + ":" + hi + ":" + Math.Round(above * 100);
        }

        // "usual price:days": the median of the daily average lowest price, over the last 14 days (3+ days)
        static string Usual(Dictionary<int, double[]> days)
        {
            var list = days.Values.Where(b => b[1] >= 4).Select(b => b[0] / b[1]).OrderBy(x => x).ToList();
            if (list.Count < 3) return null;
            double med = list.Count % 2 == 1 ? list[list.Count / 2] : (list[list.Count / 2 - 1] + list[list.Count / 2]) / 2;
            return ((long)med) + ":" + list.Count;
        }

        // the houses Steamwheedle matched to yours (it saves them in its saved variables), or null
        HashSet<int> MyHouses()
        {
            try
            {
                string wtf = System.IO.Path.GetFullPath(System.IO.Path.Combine(AddOns, "..", "..", "WTF", "Account"));
                if (!Directory.Exists(wtf)) return null;
                FileInfo newest = null;
                foreach (var acc in Directory.GetDirectories(wtf))
                {
                    var f = new FileInfo(System.IO.Path.Combine(acc, "SavedVariables", "SteamwheedleMarket.lua"));
                    if (f.Exists && (newest == null || f.LastWriteTimeUtc > newest.LastWriteTimeUtc)) newest = f;
                }
                if (newest == null) return null;
                string text;
                using (var fs = new FileStream(newest.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                using (var rd = new StreamReader(fs)) text = rd.ReadToEnd();
                var m = Regex.Match(text, "\\[\"blizzHouses\"\\]\\s*=\\s*\"([^\"]*)\"");
                if (!m.Success) return null;
                var set = new HashSet<int>();
                foreach (Match x in Regex.Matches(m.Groups[1].Value, "=(\\d+)")) set.Add(int.Parse(x.Groups[1].Value));
                return set.Count > 0 ? set : null;
            }
            catch { return null; }
        }

        // ---------- state on disk (so a restart keeps going)
        string SnapFile(int id) { return System.IO.Path.Combine(State, "snapshot_" + id + ".txt"); }
        string StatsFile(int id) { return System.IO.Path.Combine(State, "sales_" + id + ".txt"); }
        string HoursFile(int id) { return System.IO.Path.Combine(State, "hours_" + id + ".txt"); }
        string PricesFile(int id) { return System.IO.Path.Combine(State, "prices_" + id + ".txt"); }

        static string Nums(double[] a)
        {
            var sb = new StringBuilder();
            for (int i = 0; i < a.Length; i++) { if (i > 0) sb.Append(' '); sb.Append(a[i].ToString("0.###", CultureInfo.InvariantCulture)); }
            return sb.ToString();
        }
        static double[] ParseNums(string[] f, int from)
        {
            var a = new double[48];
            for (int i = 0; i < 48 && from + i < f.Length; i++) a[i] = double.Parse(f[from + i], CultureInfo.InvariantCulture);
            return a;
        }

        // Endpoint caches keep independently published halves across unloads/restarts.
        string PartFile(int id, bool commodities) { return Path.Combine(State, "part_" + id + (commodities ? "_commodities.txt" : "_auctions.txt")); }
        internal void SavePart(House h, bool commodities)
        {
            var data = commodities ? h.Commodities : h.Auctions;
            string path = PartFile(h.Id, commodities), tmp = path + ".tmp";
            using (var writer = new StreamWriter(tmp, false, new UTF8Encoding(false)))
            {
                writer.WriteLine("t " + Unix(commodities ? h.CommoditiesT : h.AuctionsT));
                foreach (var kv in data) writer.WriteLine(kv.Key + " " + kv.Value.Item + " " + kv.Value.Unit + " " + kv.Value.Qty + " " + kv.Value.Left);
            }
            if (File.Exists(path)) File.Replace(tmp, path, null); else File.Move(tmp, path);
        }
        internal void LoadPart(House h, bool commodities)
        {
            var data = new Dictionary<long, Listing>();
            DateTime stamp = DateTime.MinValue;
            string path = PartFile(h.Id, commodities);
            try
            {
                if (File.Exists(path)) foreach (string line in File.ReadLines(path))
                {
                    var f = line.Split(SP);
                    if (f[0] == "t") stamp = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(long.Parse(f[1]));
                    else if (f.Length == 5) data.Add(long.Parse(f[0]), new Listing { Item = int.Parse(f[1]), Unit = long.Parse(f[2]), Qty = int.Parse(f[3]), Left = byte.Parse(f[4]) });
                    else throw new InvalidDataException("Invalid endpoint cache");
                }
            }
            catch (Exception ex) { Log("Reloading endpoint " + h.Id + ": " + ex.Message); data.Clear(); stamp = DateTime.MinValue; }
            // Old installations have only a combined snapshot. Fetch each half once;
            // never treat a 304 as an empty half or compare a partial snapshot.
            if (commodities) { h.Commodities = data; h.CommoditiesT = stamp; }
            else { h.Auctions = data; h.AuctionsT = stamp; }
        }
        internal static void ReleaseHouse(House h)
        {
            h.Now = new Dictionary<long, Listing>();
            h.Auctions = new Dictionary<long, Listing>(); h.Commodities = new Dictionary<long, Listing>();
            h.Stats = new Dictionary<int, Dictionary<int, double[]>>();
            h.Hours = new Dictionary<int, double[]>(); h.All = new double[48];
            h.PriceHours = new Dictionary<int, double[]>();
            h.Daily = new Dictionary<int, Dictionary<int, double[]>>();
            h.Competition = new Dictionary<int, Dictionary<int, double[]>>();
        }

        void SaveHouse(House h)
        {
            var sb = new StringBuilder();
            sb.Append("t ").Append(h.SnapT).Append(' ').Append(Unix(h.AuctionsT)).Append(' ').Append(Unix(h.CommoditiesT)).Append('\n');
            foreach (var kv in h.Now)
                sb.Append(kv.Key).Append(' ').Append(kv.Value.Item).Append(' ').Append(kv.Value.Unit).Append(' ').Append(kv.Value.Qty).Append(' ').Append(kv.Value.Left).Append('\n');
            WriteAtomic(SnapFile(h.Id), sb.ToString());
            int cutoff = Day(Unix(DateTime.UtcNow)) - KeepDays;
            var st = new StringBuilder();
            foreach (var item in h.Stats)
                foreach (var d in item.Value)
                    if (d.Key > cutoff)
                        st.Append(item.Key).Append(' ').Append(d.Key).Append(' ').Append(d.Value[0].ToString("0.00", CultureInfo.InvariantCulture)).Append(' ').Append(d.Value[1].ToString("0", CultureInfo.InvariantCulture)).Append('\n');
            WriteAtomic(StatsFile(h.Id), st.ToString());
            var cp = new StringBuilder();
            foreach (var item in h.Competition)
                foreach (var d in item.Value)
                    if (d.Key > cutoff) cp.Append(item.Key).Append(' ').Append(d.Key).Append(' ').Append(Nums(d.Value)).Append('\n');
            WriteAtomic(System.IO.Path.Combine(State, "competition_" + h.Id + ".txt"), cp.ToString());
            var hs = new StringBuilder();
            hs.Append("F ").Append(h.FadeDay).Append('\n');
            hs.Append("A ").Append(Nums(h.All)).Append('\n');
            foreach (var kv in h.Hours) hs.Append(kv.Key).Append(' ').Append(Nums(kv.Value)).Append('\n');
            WriteAtomic(HoursFile(h.Id), hs.ToString());
            var ps = new StringBuilder();
            ps.Append("F ").Append(h.PriceFadeDay).Append('\n');
            foreach (var kv in h.PriceHours) ps.Append("P ").Append(kv.Key).Append(' ').Append(Nums(kv.Value)).Append('\n');
            foreach (var item in h.Daily)
                foreach (var d in item.Value)
                    ps.Append("D ").Append(item.Key).Append(' ').Append(d.Key).Append(' ').Append(d.Value[0].ToString("0", CultureInfo.InvariantCulture)).Append(' ').Append(d.Value[1].ToString("0", CultureInfo.InvariantCulture)).Append('\n');
            WriteAtomic(PricesFile(h.Id), ps.ToString());
        }

        void LoadHouse(House h)
        {
            ReleaseHouse(h);
            h.SnapT = 0; h.AuctionsT = h.CommoditiesT = DateTime.MinValue;
            try
            {
                if (File.Exists(SnapFile(h.Id)))
                {
                    foreach (var line in File.ReadLines(SnapFile(h.Id)))
                    {
                        var f = line.Split(SP);
                        if (f[0] == "t")
                        {
                            h.SnapT = long.Parse(f[1]);
                            if (f.Length > 3)
                            {
                                h.AuctionsT = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(long.Parse(f[2]));
                                h.CommoditiesT = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(long.Parse(f[3]));
                            }
                            continue;
                        }
                        if (f.Length < 5) continue;
                        h.Now[long.Parse(f[0])] = new Listing { Item = int.Parse(f[1]), Unit = long.Parse(f[2]), Qty = int.Parse(f[3]), Left = byte.Parse(f[4]) };
                    }
                }
                if (File.Exists(StatsFile(h.Id)))
                {
                    foreach (var line in File.ReadLines(StatsFile(h.Id)))
                    {
                        var f = line.Split(SP);
                        if (f.Length < 4) continue;
                        int item = int.Parse(f[0]), day = int.Parse(f[1]);
                        Dictionary<int, double[]> days;
                        if (!h.Stats.TryGetValue(item, out days)) { days = new Dictionary<int, double[]>(); h.Stats[item] = days; }
                        days[day] = new double[] { double.Parse(f[2], CultureInfo.InvariantCulture), double.Parse(f[3], CultureInfo.InvariantCulture) };
                    }
                }
                string compFile = System.IO.Path.Combine(State, "competition_" + h.Id + ".txt");
                if (File.Exists(compFile))
                    foreach (var line in File.ReadLines(compFile))
                    {
                        var f = line.Split(SP);
                        if (f.Length < 6) continue;
                        int item = int.Parse(f[0]);
                        Dictionary<int, double[]> days;
                        if (!h.Competition.TryGetValue(item, out days)) { days = new Dictionary<int, double[]>(); h.Competition[item] = days; }
                        var row = new double[8];
                        for (int i = 0; i < 8 && i + 2 < f.Length; i++) row[i] = double.Parse(f[i + 2], CultureInfo.InvariantCulture);
                        days[int.Parse(f[1])] = row;
                    }
                if (File.Exists(HoursFile(h.Id)))
                {
                    foreach (var line in File.ReadLines(HoursFile(h.Id)))
                    {
                        var f = line.Split(SP);
                        if (f[0] == "F") h.FadeDay = int.Parse(f[1]);
                        else if (f[0] == "A") h.All = ParseNums(f, 1);
                        else if (f.Length >= 49) h.Hours[int.Parse(f[0])] = ParseNums(f, 1);
                    }
                }
                if (File.Exists(PricesFile(h.Id)))
                {
                    foreach (var line in File.ReadLines(PricesFile(h.Id)))
                    {
                        var f = line.Split(SP);
                        if (f[0] == "F") h.PriceFadeDay = int.Parse(f[1]);
                        else if (f[0] == "P" && f.Length >= 50) h.PriceHours[int.Parse(f[1])] = ParseNums(f, 2);
                        else if (f[0] == "D" && f.Length >= 5)
                        {
                            int item = int.Parse(f[1]);
                            Dictionary<int, double[]> days;
                            if (!h.Daily.TryGetValue(item, out days)) { days = new Dictionary<int, double[]>(); h.Daily[item] = days; }
                            days[int.Parse(f[2])] = new double[] { double.Parse(f[3], CultureInfo.InvariantCulture), double.Parse(f[4], CultureInfo.InvariantCulture) };
                        }
                    }
                }
            }
            catch (Exception ex) { Log("couldn't read the saved state of house " + h.Id + ": " + ex.Message); h.Now.Clear(); h.SnapT = 0; }
        }

        static void WriteAtomic(string path, string text)
        {
            string tmp = path + ".tmp";
            File.WriteAllText(tmp, text, new UTF8Encoding(false));
            if (File.Exists(path)) File.Delete(path);
            File.Move(tmp, path);
        }

        // ---------- one round: every house, new snapshots only
        public void Round()
        {
            Set = Settings.Load(Set.Path);
            if (Set.ClientId.Length == 0 || Set.Secret.Length == 0) { Status = "add your Client ID and Secret to settings.ini"; return; }
            DateTime lm;
            var index = api.Get(api.HousesPath, DateTime.MinValue, out lm) as Dictionary<string, object>;
            var list = index != null && index.ContainsKey("auctions") ? index["auctions"] as object[] : null;
            if (list == null) throw new Exception("the list of auction houses came back empty");
            int updated = 0;
            foreach (var o in list)
            {
                var hd = o as Dictionary<string, object>;
                if (hd == null || !hd.ContainsKey("id")) continue;
                int id = Convert.ToInt32(hd["id"]);
                House h;
                if (!Houses.TryGetValue(id, out h))
                {
                    h = new House { Id = id };
                    h.Name = hd.ContainsKey("name") ? Convert.ToString(hd["name"]) : ("House " + id);
                    h.Faction = FactionOf(h.Name);
                    Houses[id] = h;
                }
                if (h.Empty) continue;
                try
                {
                    LoadHouse(h);
                    h.RequiresCommodities = h.CommoditiesT > DateTime.MinValue;
                    LoadPart(h, false); LoadPart(h, true);
                    if (Update(h)) updated++;
                }
                catch (Exception ex) { Log(h.Name + " " + id + ": " + ex.Message); }
                finally { ReleaseHouse(h); GC.Collect(); }
            }
            // Re-export loaded snapshots on startup too, so new export fields do not have to
            // wait for Blizzard to publish another snapshot after a companion upgrade.
            if (updated > 0 || (LastUpdate == DateTime.MinValue && Houses.Values.Any(x => !x.Empty && x.SnapT > 0))) { WriteAddon(); LastUpdate = DateTime.Now; }
            Status = "last data " + (LastUpdate == DateTime.MinValue ? "none yet" : LastUpdate.ToString("HH:mm")) + ", " + Houses.Values.Count(x => !x.Empty && x.SnapT > 0) + " houses";
        }

        void FetchPart(House h, bool commodities)
        {
            DateTime stamp;
            var root = api.Get(commodities ? api.CommoditiesPath(h.Id) : api.HousePath(h.Id), commodities ? h.CommoditiesT : h.AuctionsT, out stamp);
            if (root == null) return;
            var dict = root as Dictionary<string, object>;
            if (dict == null || !dict.ContainsKey("auctions"))
            {
                if (!commodities) { h.Empty = true; Log(h.Name + " " + h.Id + ": empty, skipped"); return; }
                throw new InvalidDataException("Missing commodities auctions field");
            }
            var parsed = ParseList(root, commodities);
            if (commodities) { h.Commodities = parsed; h.CommoditiesT = stamp; }
            else { h.Auctions = parsed; h.AuctionsT = stamp; }
            SavePart(h, commodities);
        }

        bool Update(House h)
        {
            FetchPart(h, false);
            if (h.Empty) return false;
            // Parsing expands JSON substantially. Drop the first response graph before
            // downloading the other feed instead of keeping both graphs alive together.
            GC.Collect();
            bool commoditiesFailed = false;
            try { FetchPart(h, true); }
            catch (Exception ex) { Log(h.Name + " " + h.Id + " commodities: " + ex.Message); commoditiesFailed = true; }
            if (h.AuctionsT == DateTime.MinValue || (commoditiesFailed && h.RequiresCommodities)) return false;
            // the two halves of a snapshot come out at about the same time: wait for both
            if (Math.Abs((h.AuctionsT - h.CommoditiesT).TotalMinutes) > 30 && h.CommoditiesT > DateTime.MinValue) return false;
            var cur = new Dictionary<long, Listing>(h.Auctions);
            foreach (var kv in h.Commodities) cur[kv.Key] = kv.Value;
            long curT = Unix(h.AuctionsT > h.CommoditiesT ? h.AuctionsT : h.CommoditiesT);
            if (curT <= h.SnapT) return false;
            if (h.SnapT > 0 && h.Now.Count > 0)
            {
                // a snapshot with far fewer auctions is probably cut short: don't compare with it
                if (cur.Count < h.Now.Count * 0.6) { Log(h.Name + " " + h.Id + ": snapshot looks incomplete (" + cur.Count + " vs " + h.Now.Count + "), skipped"); return false; }
                Compare(h, h.Now, cur, h.SnapT, curT);
            }
            NotePrices(h, cur, curT);
            h.Now = cur;
            h.SnapT = curT;
            SaveHouse(h);
            return true;
        }

        // units sold per watched hour, for each hour of the day (UTC), "r0,r1,...,r23" (-1 = not watched)
        static string Rates(double[] a)
        {
            var sb = new StringBuilder();
            for (int i = 0; i < 24; i++)
            {
                if (i > 0) sb.Append(',');
                sb.Append(a[i] >= 0.5 ? (a[24 + i] / a[i]).ToString("0.###", CultureInfo.InvariantCulture) : "-1");
            }
            return sb.ToString();
        }

        // Shared interval segments keep the dated export compact: one Rome calendar conversion
        // per comparison, with item-specific units and explicit zero observations.
        internal static string RomeSegments(long start, long end)
        {
            var zone = TimeZoneInfo.FindSystemTimeZoneById("W. Europe Standard Time");
            var epoch = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc);
            var sb = new StringBuilder();
            for (long t = start; t < end; )
            {
                long next = Math.Min(end, (t / 3600 + 1) * 3600);
                DateTime local = TimeZoneInfo.ConvertTimeFromUtc(epoch.AddSeconds(t), zone);
                int weekday = ((int)local.DayOfWeek + 6) % 7 + 1;
                sb.Append(local.ToString("yyyyMMdd", CultureInfo.InvariantCulture)).Append(':').Append(weekday).Append(':').Append(local.Hour).Append(':')
                    .Append(((next - t) / 3600.0).ToString("0.########", CultureInfo.InvariantCulture)).Append(':')
                    .Append(((next - t) / (double)(end - start)).ToString("0.########", CultureInfo.InvariantCulture)).Append(';');
                t = next;
            }
            return sb.ToString();
        }

        internal string TimelineExport(int house, long now)
        {
            string dir = System.IO.Path.Combine(State, "timeline_" + house);
            var slots = new List<string>();
            var items = new SortedDictionary<int, StringBuilder>();
            long latest = 0;
            if (Directory.Exists(dir)) foreach (string path in Directory.GetFiles(dir, "*.gz").OrderBy(x => x))
            {
                long stamp;
                if (!long.TryParse(System.IO.Path.GetFileNameWithoutExtension(path), out stamp) || stamp < now - 28L * 86400 || stamp > now + 300) continue;
                try
                {
                    var records = new Dictionary<int, double>();
                    long start, end;
                    using (var file = File.OpenRead(path))
                    using (var zip = new System.IO.Compression.GZipStream(file, System.IO.Compression.CompressionMode.Decompress))
                    using (var reader = new StreamReader(zip))
                    {
                        string[] header = (reader.ReadLine() ?? "").Split(' ');
                        if (header.Length != 3 || header[0] != "v1" || !long.TryParse(header[1], out start) || !long.TryParse(header[2], out end)
                            || end != stamp || end <= start || end - start > 10800 || start < latest) continue;
                        string line;
                        while ((line = reader.ReadLine()) != null)
                        {
                            string[] f = line.Split(' '); int id; double units;
                            if (f.Length != 2 || !int.TryParse(f[0], out id) || id <= 0 || !double.TryParse(f[1], NumberStyles.Float, CultureInfo.InvariantCulture, out units)
                                || double.IsNaN(units) || double.IsInfinity(units) || units < 0) throw new InvalidDataException("Invalid timeline record");
                            records[id] = units;
                        }
                    }
                    slots.Add(RomeSegments(start, end)); latest = end;
                    foreach (var r in records)
                    {
                        StringBuilder value;
                        if (!items.TryGetValue(r.Key, out value)) { value = new StringBuilder(); items[r.Key] = value; }
                        value.Append(slots.Count).Append(':').Append(r.Value.ToString("0.###", CultureInfo.InvariantCulture)).Append(';');
                    }
                }
                catch (Exception ex) { Log("Skipped timeline export record: " + ex.Message); }
            }
            var output = new StringBuilder("timing = { v=1, zone=\"Europe/Rome\", latest=");
            output.Append(latest).Append(", slots={");
            foreach (string slot in slots) output.Append('"').Append(slot).Append("\",");
            output.Append("}, items={");
            foreach (var item in items) output.Append('[').Append(item.Key).Append("]=\"").Append(item.Value).Append("\",");
            return output.Append("} },\n").ToString();
        }

        // ---------- the data addon
        void WriteAddon()
        {
            Directory.CreateDirectory(DataDir);
            WriteAtomic(System.IO.Path.Combine(DataDir, "SteamwheedleMarket_Data.toc"),
                "## Interface: 16001\r\n## Title: Steamwheedle Market Data\r\n## Notes: Hourly auction house data from Blizzard, written by the Steamwheedle Market Data companion. Read by Steamwheedle Market.\r\n## Author: Steamwheedle Market Data companion\r\n\r\nData.lua\r\n");
            string output = Path.Combine(DataDir, "Data.lua"), temporary = output + ".tmp";
            using (var writer = new StreamWriter(temporary, false, new UTF8Encoding(false)))
            {
                var sb = new StringBuilder();
                long now = Unix(DateTime.UtcNow);
                int today = Day(now);
                sb.Append("-- Written by the Steamwheedle Market Data companion. Don't edit: it's rewritten every hour.\n");
                sb.Append("SteamwheedleMarketData = { v = 1, made = ").Append(now).Append(", region = \"").Append(Set.Region).Append("\", ruleset = ").Append(Set.Ruleset).Append(", houses = {\n");
                var mine = MyHouses();
                writer.Write(sb.ToString()); sb.Length = 0;
                foreach (var h in Houses.Values.OrderBy(x => x.Id))
                {
                    if (h.Empty || h.SnapT == 0) continue;
                    try
                    {
                        LoadHouse(h);
                        sb.Append("[").Append(h.Id).Append("] = { name = \"").Append(h.Name.Replace("\\", "").Replace("\"", "")).Append("\", faction = \"").Append(h.Faction).Append("\", t = ").Append(h.SnapT).Append(",\n");
                        // prices: lowest, average of the cheapest 20% of units, units listed, snapshot time
                        var byItem = new Dictionary<int, List<Listing>>();
                        foreach (var l in h.Now.Values)
                        {
                            List<Listing> li;
                            if (!byItem.TryGetValue(l.Item, out li)) { li = new List<Listing>(); byItem[l.Item] = li; }
                            li.Add(l);
                        }
                        sb.Append("p = {");
                        foreach (var kv in byItem)
                        {
                            var li = kv.Value.OrderBy(x => x.Unit).ToList();
                            long listed = li.Sum(x => (long)x.Qty);
                            long want = Math.Max(1, listed / 5), got = 0;
                            double cost = 0;
                            foreach (var l in li)
                            {
                                long k = Math.Min(l.Qty, want - got);
                                cost += k * (double)l.Unit; got += k;
                                if (got >= want) break;
                            }
                            sb.Append('[').Append(kv.Key).Append("]=\"").Append(li[0].Unit).Append(':').Append((long)(cost / Math.Max(1, got))).Append(':').Append(listed).Append(':').Append(h.SnapT).Append(':').Append(li.Count).Append("\",");
                        }
                        sb.Append("},\ns = {");
                        // sales over the last 7 days: units sold, hours watched
                        // "units:hours:days:steadiness": days = days watched 12+ hours; steadiness = how much the
                        // daily pace varies (standard deviation / average; 0 = the same every day)
                        foreach (var kv in h.Stats)
                        {
                            double hours = 0, units = 0;
                            var rates = new List<double>();
                            foreach (var d in kv.Value)
                                if (d.Key > today - KeepDays)
                                {
                                    hours += d.Value[0]; units += d.Value[1];
                                    if (d.Value[0] >= 12) rates.Add(d.Value[1] / d.Value[0] * 24);
                                }
                            if (hours <= 0) continue;
                            double cv = -1;
                            if (rates.Count >= 2)
                            {
                                double mean = rates.Average();
                                double sd = Math.Sqrt(rates.Sum(r => (r - mean) * (r - mean)) / (rates.Count - 1));
                                cv = mean > 0 ? sd / mean : -1;
                            }
                            sb.Append('[').Append(kv.Key).Append("]=\"").Append(units.ToString("0", CultureInfo.InvariantCulture)).Append(':').Append(hours.ToString("0.0", CultureInfo.InvariantCulture))
                              .Append(':').Append(rates.Count).Append(':').Append(cv.ToString("0.00", CultureInfo.InvariantCulture)).Append("\",");
                        }
                        sb.Append("},\n");
                        sb.Append("rp = {");
                        foreach (var item in h.Competition)
                        {
                            double hours = 0, hits = 0, samples = 0, latest = 0, arrivals = 0, competitive = 0, units = 0, countHours = 0;
                            foreach (var d in item.Value)
                                if (d.Key > today - KeepDays) { hours += d.Value[0]; hits += d.Value[1]; samples += d.Value[2]; latest = Math.Max(latest, d.Value[3]); arrivals += d.Value[4]; competitive += d.Value[5]; units += d.Value[6]; countHours += d.Value[7]; }
                            if (hours > 0) sb.Append('[').Append(item.Key).Append("]=\"").Append(hours.ToString("0.###", CultureInfo.InvariantCulture)).Append(':').Append(hits).Append(':').Append(samples).Append(':').Append(latest.ToString("0", CultureInfo.InvariantCulture)).Append(':').Append(arrivals.ToString("0", CultureInfo.InvariantCulture)).Append(':').Append(competitive.ToString("0", CultureInfo.InvariantCulture)).Append(':').Append(units.ToString("0", CultureInfo.InvariantCulture)).Append(':').Append(countHours.ToString("0.###", CultureInfo.InvariantCulture)).Append("\",");
                        }
                        sb.Append("},\n");
                        // sales per hour of the day (UTC): the whole house, and items with enough sales
                        // when to buy, and the usual price: only for your houses once Steamwheedle has matched them
                        // (they'd make the file big for all twelve)
                        if (mine == null || mine.Contains(h.Id))
                        {
                            sb.Append(TimelineExport(h.Id, now));
                            sb.Append("bt = {");
                            foreach (var kv in h.PriceHours)
                            {
                                string bt = BuyTime(kv.Value);
                                if (bt != null) sb.Append('[').Append(kv.Key).Append("]=\"").Append(bt).Append("\",");
                            }
                            sb.Append("},\nu = {");
                            foreach (var kv in h.Daily)
                            {
                                string u = Usual(kv.Value);
                                if (u != null) sb.Append('[').Append(kv.Key).Append("]=\"").Append(u).Append("\",");
                            }
                            sb.Append("},\n");
                        }
                        sb.Append("hp = \"").Append(Rates(h.All)).Append("\",\nhi = {");
                        foreach (var kv in h.Hours)
                        {
                            double u = 0;
                            for (int i = 24; i < 48; i++) u += kv.Value[i];
                            if (u < 15) continue;
                            sb.Append('[').Append(kv.Key).Append("]=\"").Append(Rates(kv.Value)).Append("\",");
                        }
                        sb.Append("} },\n");
                        writer.Write(sb.ToString()); sb = new StringBuilder();
                    }
                    finally { ReleaseHouse(h); GC.Collect(); }
                }
                writer.Write("} }\n");
            }
            if (File.Exists(output)) File.Replace(temporary, output, null); else File.Move(temporary, output);
        }
    }

    // ------------------------------------------------------------------ tray app

    class App : ApplicationContext
    {
        readonly Collector col;
        readonly NotifyIcon icon;
        readonly Thread worker;
        readonly ManualResetEvent wake = new ManualResetEvent(false);
        volatile bool stop;
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run", RunName = "SteamwheedleMarketData";
        readonly ToolStripMenuItem startItem;

        public App(string dir)
        {
            col = new Collector(dir);
            var menu = new ContextMenuStrip();
            menu.Items.Add("Get new data now", null, delegate { wake.Set(); });
            menu.Items.Add("Open the log", null, delegate { OpenFile(System.IO.Path.Combine(col.Dir, "log.txt")); });
            menu.Items.Add("Open settings.ini", null, delegate { OpenFile(System.IO.Path.Combine(col.Dir, "settings.ini")); });
            startItem = new ToolStripMenuItem("Start with Windows", null, delegate { SetAutostart(!IsAutostart()); startItem.Checked = IsAutostart(); });
            menu.Items.Add(startItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add("Exit", null, delegate { stop = true; wake.Set(); icon.Visible = false; ExitThread(); });
            icon = new NotifyIcon { Icon = SystemIcons.Information, Text = "Steamwheedle Market Data: starting", ContextMenuStrip = menu, Visible = true };
            icon.DoubleClick += delegate { OpenFile(System.IO.Path.Combine(col.Dir, "log.txt")); };
            // keeps gathering: start with Windows unless settings.ini says autostart = false
            if (col.Set.Autostart && !IsAutostart()) SetAutostart(true);
            startItem.Checked = IsAutostart();
            worker = new Thread(Loop) { IsBackground = true };
            worker.Start();
        }

        static void OpenFile(string path) { try { if (File.Exists(path)) System.Diagnostics.Process.Start("notepad.exe", "\"" + path + "\""); } catch { } }

        bool IsAutostart()
        {
            using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue(RunName) != null;
        }
        void SetAutostart(bool on)
        {
            try
            {
                using (var k = Registry.CurrentUser.CreateSubKey(RunKey))
                {
                    if (on) k.SetValue(RunName, "\"" + Application.ExecutablePath + "\"");
                    else if (k.GetValue(RunName) != null) k.DeleteValue(RunName);
                }
            }
            catch (Exception ex) { col.Log("start with Windows: " + ex.Message); }
        }

        void Loop()
        {
            col.Log("started (region " + col.Set.Region + ", ruleset " + col.Set.Ruleset + ")");
            int failures = 0;
            while (!stop)
            {
                try { col.Round(); failures = 0; }
                catch (Exception ex) { failures++; col.Status = "error: " + ex.Message; col.Log("error: " + ex.Message); }
                // All house data is now on disk. Collect large temporary parsing/export
                // graphs once before the ten-minute sleep, including after failed rounds.
                GC.Collect();
                col.Log("idle: " + col.Status + "; managed memory " + (GC.GetTotalMemory(false) / 1048576.0).ToString("0.0", CultureInfo.InvariantCulture) + " MB");
                SetText("Steamwheedle Market Data: " + col.Status);
                // new snapshots come about once an hour: look every 10 minutes (an unchanged one costs
                // almost nothing), longer after repeated errors
                int minutes = failures == 0 ? 10 : Math.Min(60, 10 * failures);
                wake.Reset();
                wake.WaitOne(TimeSpan.FromMinutes(minutes));
            }
        }

        void SetText(string t)
        {
            if (t.Length > 63) t = t.Substring(0, 63);
            try { icon.Text = t; } catch { }
        }
    }

    static class Program
    {
        [STAThread]
        static void Main()
        {
            bool created;
            using (var m = new Mutex(true, "SteamwheedleMarketDataCompanion", out created))
            {
                if (!created) { MessageBox.Show("Steamwheedle Market Data is already running (look in the system tray).", "Steamwheedle Market Data"); return; }
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;   // TLS 1.2
                ServicePointManager.Expect100Continue = false;
                Application.EnableVisualStyles();
                string dir = System.IO.Path.GetDirectoryName(Application.ExecutablePath);
                Application.Run(new App(dir));
            }
        }
    }
}
