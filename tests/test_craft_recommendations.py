import unittest
from datetime import datetime, timezone
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]


class RecommendationTests(unittest.TestCase):
    def test_quantity_cap_and_profit_optimizer(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute('''
        PT={};now=10000;time=function()return now end
        stock=0; listed=10; refresh=0
        ns={db={},MarketKey=function(h)return h end,ItemCounts=function()return stock end,
          GetPrice=function()return {100,100,listed}end,
          BlizzData={NewListings=function()return {refresh24=refresh}end}}
        SellHouse=function(e)return e.sellAt end
        PT.PerDay=function()return 65 end
        e={id=1,outputID=42,sellAt="Horde",sale=1000,buyComplete=true,qty=1,
          lines={{qty=1,m={itemID=2,buyFrom="Vendor",buyUnit=100}}}}
        ''')
        source=(ROOT/'Crafting/ProfessionTags.lua').read_text(encoding='utf-8')
        lua.execute(source[source.index('local BATCH_DAYS,'):source.index('-- one line for the card')])
        lua.execute('''
        local b=PT.Batch(e);assert(b.crafts==13 and b.units==13 and b.allowance.target==13)
        refresh=2;b=PT.Batch(e);assert(b.crafts==6 and b.allowance.busy)
        listed=200;b=PT.Batch(e);assert(b.crafts==3 and b.allowance.crowded)
        stock=54;b=PT.Batch(e);assert(b.stockLimit and not b.crafts)
        stock=0;listed=10;refresh=0;e.qty=5
        b=PT.Batch(e);assert(b.crafts==2 and b.units==10)
        ns.db.webDashboard={auctions={
          a={market="Horde",t=9999,rows={{id=42,auctionID=1,qty=5,timeLeft=100}}},
          b={market="Horde",t=9999,rows={{id=42,auctionID=1,qty=5,timeLeft=100}}},
          c={market="Horde",t=1,rows={{id=42,auctionID=2,qty=99,timeLeft=100}}},
          d={market="Alliance",t=9999,rows={{id=42,auctionID=3,qty=99,timeLeft=100}}}}}
        b=PT.Batch(e);assert(b.crafts==1 and b.allowance.posted==5 and b.allowance.stale)
        ns.db.webDashboard=nil;PT.PerDay=function()return 2 end
        b=PT.Batch(e);assert(b.stockLimit and b.allowance.target==0)
        PT.PerDay=function()return nil end;assert(PT.Batch(e).noRate)
        PT.PerDay=function()return 65 end;e.sale=1
        b=PT.Batch(e);assert(b.none and not b.stockLimit and b.allowance)
        ''')

    def test_rome_windows_and_missing_data(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        lua.execute('ns={}');lua.execute('(assert(loadstring(...)))("test",ns)',(ROOT/'Market/SalesTiming.lua').read_text(encoding='utf-8'))
        def stamp(s): return datetime.fromisoformat(s).replace(tzinfo=timezone.utc).timestamp()
        lua.globals().date=lambda fmt,t: lua.table_from({'year':datetime.fromtimestamp(t,timezone.utc).year})
        lua.execute('ns.Time={}')
        lua.globals().ns.Time.DaysFromCivil=lambda y,m,d: int(datetime(y,m,d,tzinfo=timezone.utc).timestamp()/86400)
        for moment,expected in [('2026-03-29T00:59:59',1),('2026-03-29T01:00:00',2),('2026-10-25T00:59:59',2),('2026-10-25T01:00:00',1)]:
            self.assertEqual(lua.globals().ns.SalesTiming.RomeOffset(stamp(moment)),expected)
        lua.globals().now=stamp('2026-12-08T12:00:00')
        lua.execute('''
        time=function()return now end
        house={t=now,hp="1,1,1,1",hi={}}
        ns.BlizzData={HouseFor=function()return house end}
        local S=ns.SalesTiming
        assert(S.SellWindow(42,"Horde")==nil) -- no whole-house fallback
        local rates={};for i=1,24 do rates[i]=0 end
        rates[18]=10;rates[19]=10;rates[20]=10
        house.hi[42]=table.concat(rates,",")
        local r=S.SellWindow(42,"Horde");assert(r.legacy and r.text=="18:00-21:00 Rome")
        house.timing={v=1,zone="Europe/Rome",latest=now,slots={"20261207:1:18:1:1;20261207:1:19:1:1;20261207:1:20:1:1;"},items={[43]="1:5;"}}
        r=S.SellWindow(43,"Horde");assert(r.weekly and r.early and r.text:find("Mon 18:00"))
        now=now+21601;assert(S.SellWindow(42,"Horde").stale)
        ''')


if __name__=='__main__': unittest.main()
