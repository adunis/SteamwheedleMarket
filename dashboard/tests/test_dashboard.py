import sys
import tempfile
import time
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from server import LuaData, competition, own_times, deposit_info


class DataTests(unittest.TestCase):
    def test_deposits_distinguish_unknown_and_non_vendor(self):
        self.assertIsNone(deposit_info({},42,'Horde')['deposit24'])
        self.assertEqual(deposit_info({'vendorSell':{42:0}},42,'Horde')['deposit24'],1)
        self.assertEqual(deposit_info({'vendorSell':{42:10000}},42,'Horde')['deposit24'],3000)
        self.assertEqual(deposit_info({'vendorSell':{42:10000}},42,'Neutral')['deposit24'],15000)
        d=deposit_info({'vendorSell':{42:0},'deposits':{'Horde':{42:19}}},42,'Horde')
        self.assertEqual(d['deposit24'],19)
        self.assertFalse(d['depositEstimated'])

    def test_literal_reader(self):
        d=LuaData(r'''{[12]="Elixir", nested={true,false,4.5e2}, name="Bab\195\160", note="a\n\"b", missing=nil}''').value()
        self.assertEqual(d[12],'Elixir')
        self.assertEqual(d['nested'],{1:True,2:False,3:450})
        self.assertEqual(d['name'],'Babà')
        self.assertEqual(d['note'],'a\n"b')
        self.assertNotIn('missing',d)

    def test_does_not_execute_lua(self):
        with self.assertRaises(ValueError):
            LuaData('{value=os.execute("not a literal")}').value()

    def test_competition_and_distinct_exposure(self):
        # 24 hours of old interval history; listing counts collected for only 2 hours.
        r=competition([24,6,24,100000,10,4,50,2],100000)
        self.assertEqual(r['hours'],4)
        self.assertEqual(r['newHour'],5)
        self.assertEqual(r['competitiveHour'],2)
        self.assertEqual(r['newUnitsHour'],25)
        self.assertAlmostEqual(r['newHour']*24/1000,.12)

    def test_old_records_do_not_claim_zero_arrivals(self):
        self.assertNotIn('newHour',competition([24,6,24,100000],100000))

    def test_learning_and_stale(self):
        self.assertNotIn('interval',competition([1,1,1,100000,5,4,10,1],100000))
        self.assertNotIn('newHour',competition([24,6,24,100000,5,4,10,1],130000))
        self.assertNotIn('interval',competition([24,2,24,100000],100000))
        self.assertEqual(competition([24,24,24,100000],100000)['interval'],'~1.0h or less')

    def test_reposting_does_not_reset_own_sale_clock(self):
        now=1000000
        db={'posts':{42:{1:{'t':now-14400,'q':3},2:{'t':now-7200,'q':3}}},
            'ledger':{'entries':{1:{'item':'Elixir','kind':'expired','sent':now-10800,'qty':3},
                                 2:{'item':'Elixir','kind':'sold','sent':now-3600,'qty':1},
                                 3:{'item':'Elixir','kind':'sold','sent':now,'qty':2}}}}
        r=own_times(db,{42:'Elixir'},now)[42]
        self.assertEqual(r['units'],3)
        self.assertAlmostEqual(r['hours'],11/3)


if __name__=='__main__': unittest.main()
