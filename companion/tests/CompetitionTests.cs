using System;
using System.Collections.Generic;
using System.Reflection;
using SteamwheedleCompanion;
class Test {
 static Listing L(int item,long price) {return new Listing {Item=item,Unit=price,Qty=1,Left=3};}
 static void Assert(bool b,string msg) {if(!b)throw new Exception(msg);}
 static long Stamp(string value) {return (long)(DateTime.Parse(value,null,System.Globalization.DateTimeStyles.AdjustToUniversal|System.Globalization.DateTimeStyles.AssumeUniversal)-new DateTime(1970,1,1)).TotalSeconds;}
 static void Main() {
 Assert(Collector.RomeSegments(Stamp("2026-12-06T22:30:00Z"),Stamp("2026-12-06T23:30:00Z"))=="20261206:7:23:0.5:0.5;20261207:1:0:0.5:0.5;","Rome midnight split");
 string spring=Collector.RomeSegments(Stamp("2026-03-29T00:00:00Z"),Stamp("2026-03-29T03:00:00Z"));
 Assert(spring.Contains(":7:1:") && spring.Contains(":7:3:") && !spring.Contains(":7:2:"),"spring DST skips 02");
 string autumn=Collector.RomeSegments(Stamp("2026-10-25T00:00:00Z"),Stamp("2026-10-25T02:00:00Z"));
 Assert(autumn=="20261025:7:2:1:0.5;20261025:7:2:1:0.5;","autumn repeats 02 with real exposure");

 var h=new House(); var prev=new Dictionary<long,Listing>{{1,L(10,100)},{2,L(20,200)},{3,L(30,300)}};
 var cur=new Dictionary<long,Listing>{{1,L(10,100)},{4,L(10,100)},{5,L(10,90)},{6,L(20,201)},{7,L(30,300)}};
 Collector.NoteCompetition(h,prev,cur,1800000000,1);
 int day=1800000000/86400;
 Assert(h.Competition[10][day][1]==1,"batch counted once");
 Assert(h.Competition[10][day][4]==2 && h.Competition[10][day][5]==2 && h.Competition[10][day][6]==2 && h.Competition[10][day][7]==1,"new listing and unit counts");
 Assert(h.Competition[20][day][4]==1 && h.Competition[20][day][5]==0,"all-price and competitive counts differ");
 Assert(h.Competition[20][day][1]==0,"expensive arrival ignored");
 Assert(h.Competition[30][day][1]==1,"same-price repost included");
 Collector.NoteCompetition(h,cur,cur,1800003600,1);
 Assert(h.Competition[10][day][0]==2 && h.Competition[10][day][1]==1 && h.Competition[10][day][2]==2,"unchanged IDs not arrivals");
 string dir=System.IO.Path.Combine(System.IO.Path.GetTempPath(),"swm-competition-"+Guid.NewGuid().ToString("N"),"companion");
 var c=new Collector(dir); h.Id=113;
 typeof(Collector).GetMethod("SaveHouse",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(c,new object[]{h});
 long timelineEnd=(long)(DateTime.UtcNow-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalSeconds;
 c.WriteSalesTimeline(h,timelineEnd-3600,timelineEnd,new HashSet<int>{10,20},new Dictionary<int,double>{{10,4}});
 c.WriteSalesTimeline(h,timelineEnd-3600,timelineEnd,new HashSet<int>{10},new Dictionary<int,double>{{10,99}});
 string timelineFile=System.IO.Path.Combine(c.State,"timeline_113",timelineEnd+".gz");
 using(var file=System.IO.File.OpenRead(timelineFile))
 using(var zip=new System.IO.Compression.GZipStream(file,System.IO.Compression.CompressionMode.Decompress))
 using(var reader=new System.IO.StreamReader(zip)) {
   string recorded=reader.ReadToEnd();
   Assert(recorded.Contains("10 4") && recorded.Contains("20 0") && !recorded.Contains("10 99"),"dated timeline is atomic, includes zero sales and is idempotent");
 }
 string exported=c.TimelineExport(113,timelineEnd);
 Assert(exported.Contains("zone=\"Europe/Rome\"") && exported.Contains("[10]=\"1:4;\"") && exported.Contains("[20]=\"1:0;\""),"dated export preserves zeros and item identity");
 Assert(!c.TimelineExport(113,timelineEnd+29*86400).Contains("[10]="),"export enforces retention");
 var loaded=new House {Id=113};
 typeof(Collector).GetMethod("LoadHouse",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(c,new object[]{loaded});
 Assert(loaded.Competition[10][day][1]==1 && loaded.Competition[10][day][3]==1800003600 && loaded.Competition[10][day][4]==2 && loaded.Competition[10][day][7]==2,"persist roundtrip");
 System.IO.File.WriteAllText(System.IO.Path.Combine(c.State,"competition_114.txt"),"10 "+day+" 12 4 12 1800003600\n");
 var old=new House {Id=114};
 typeof(Collector).GetMethod("LoadHouse",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(c,new object[]{old});
 Assert(old.Competition[10][day][0]==12 && old.Competition[10][day][7]==0,"legacy exposure stays separate");
 Collector.NoteCompetition(old,prev,cur,1800003600,1);
 Assert(old.Competition[10][day][0]==13 && old.Competition[10][day][7]==1 && old.Competition[10][day][4]==2,"legacy migration counts only new hours");
 Collector.NoteCompetition(h,cur,cur,1800003600+8*86400,1);
 Assert(!h.Competition[10].ContainsKey(day),"old days removed");
 h.SnapT=(long)(DateTime.UtcNow-new DateTime(1970,1,1,0,0,0,DateTimeKind.Utc)).TotalSeconds;
 h.Now=cur; h.Faction="Horde"; h.Name="Test house";
 Collector.NoteCompetition(h,prev,cur,h.SnapT,1);
 long expectedStamp=h.SnapT;
 typeof(Collector).GetMethod("SaveHouse",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(c,new object[]{h});
 h.Auctions=cur; h.AuctionsT=DateTime.UtcNow.AddHours(-1); h.CommoditiesT=DateTime.UtcNow;
 h.Commodities=new Dictionary<long,Listing>{{9,L(90,900)}};
 c.SavePart(h,false); c.SavePart(h,true);
 Collector.ReleaseHouse(h);
 Assert(h.Now.Count==0 && h.Stats.Count==0 && h.Hours.Count==0 && h.Competition.Count==0 && h.Auctions.Count==0 && h.Commodities.Count==0,"release all large collections");
 c.LoadPart(h,false); c.LoadPart(h,true);
 Assert(h.Auctions.Count==cur.Count && h.Commodities[9].Item==90 && h.CommoditiesT>h.AuctionsT,"independent endpoint caches survive unloading");
 Collector.ReleaseHouse(h);
 c.Houses[h.Id]=h;
 typeof(Collector).GetMethod("WriteAddon",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(c,new object[]{});
 string output=System.IO.File.ReadAllText(System.IO.Path.Combine(c.DataDir,"Data.lua"));
 Assert(output.Contains("rp = {") && output.Contains("[10]=\"90:90:3:"+expectedStamp+":3\""),"export includes actual listing counts");
 Assert(h.Now.Count==0 && h.Hours.Count==0 && h.Stats.Count==0,"export unloads house");
 var missing=new House {Id=999, AuctionsT=DateTime.UtcNow};
 c.LoadPart(missing,false);
 Assert(missing.AuctionsT==DateTime.MinValue,"missing endpoint forces full fetch rather than false empty 304");
 MemoryTests.Run();
 Console.WriteLine("C# competition tests passed: batches, arrivals, reposts, persistence, legacy migration, retention and Lua export.");
 }
}