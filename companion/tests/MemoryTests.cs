using System;
using System.IO;
using System.Collections.Generic;
using System.Web.Script.Serialization;
using SteamwheedleCompanion;

class MemoryTests
{
    class FakeApi : Api
    {
        public int RoundNumber;
        public FakeApi() : base(new Settings()) { }
        public override object Get(string path, DateTime since, out DateTime modified)
        {
            DateTime stamp = new DateTime(2026, 12, 9, 12, 0, 0, DateTimeKind.Utc);
            bool commodity = path.EndsWith("commodities");
            modified = stamp;
            if (path.EndsWith("/")) return new JavaScriptSerializer().DeserializeObject("{\"auctions\":[{\"id\":113,\"name\":\"Horde\"}]}");
            if (RoundNumber == 3) throw new IOException("Simulated network failure");
            if (RoundNumber == 1 && !commodity || RoundNumber == 2) modified = stamp.AddHours(1);
            if (since >= modified) return null;
            return new JavaScriptSerializer().DeserializeObject(commodity
                ? "{\"auctions\":[{\"id\":2,\"item\":{\"id\":20},\"quantity\":1,\"unit_price\":200}]}"
                : "{\"auctions\":[{\"id\":1,\"item\":{\"id\":10},\"quantity\":1,\"buyout\":100}]}");
        }
    }
    static void Check(bool value, string message) { if (!value) throw new Exception(message); }
    public static void Run()
    {
        string dir = Path.Combine(Path.GetTempPath(), "swm-memory-" + Guid.NewGuid().ToString("N"), "companion");
        Directory.CreateDirectory(dir);
        File.WriteAllText(Path.Combine(dir,"settings.ini"), "client_id=test\nsecret=test");
        var api = new FakeApi(); var c = new Collector(dir, api);
        c.Round();
        var h = c.Houses[113]; long initial = h.SnapT;
        Check(h.Now.Count == 0 && h.Hours.Count == 0, "round releases house data");
        string snapshot = File.ReadAllText(Path.Combine(c.State,"snapshot_113.txt"));
        api.RoundNumber = 1; c.Round();
        Check(h.SnapT == initial, "mismatched halves must wait");
        Check(File.ReadAllText(Path.Combine(c.State,"snapshot_113.txt")) == snapshot, "waiting preserves accepted snapshot");
        c = new Collector(dir, api); // A restart while the halves are mismatched.
        api.RoundNumber = 2; c.Round(); h = c.Houses[113];
        Check(h.SnapT == initial + 3600, "cached auctions plus new commodities complete next snapshot");
        string data = File.ReadAllText(Path.Combine(c.DataDir,"Data.lua"));
        Check(data.Contains("[10]=\"100:") && data.Contains("[20]=\"200:"), "export retains both halves");
        c.Round();
        Check(h.Now.Count == 0 && h.Commodities.Count == 0, "304 round releases caches");
        api.RoundNumber = 3; c.Round();
        Check(h.Now.Count == 0 && h.Stats.Count == 0, "failure also releases data");
        Console.WriteLine("Memory tests passed: unload, split feeds, 304, exports and failure cleanup.");
    }
}
