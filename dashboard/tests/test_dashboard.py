import sys
import tempfile
import gzip
import time
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from server import LuaData, competition, own_times, deposit_info, sales_timeline, hourly_profiles


class DataTests(unittest.TestCase):
    def test_hour_profiles_are_item_specific_and_reject_invalid_values(self):
        with tempfile.TemporaryDirectory() as temp:
            state=Path(temp)
            (state/'hours_124.txt').write_text('42 '+' '.join(['2']*24+['6']*24)+'\n43 '+' '.join(['nan']*48)+'\n')
            profiles=hourly_profiles(state,124)
            self.assertEqual(profiles[42][24],6)
            self.assertNotIn(43,profiles)
            self.assertEqual(hourly_profiles(state,999),{})

    def test_timeline_records_keep_zero_sales_and_reject_overlap(self):
        with tempfile.TemporaryDirectory() as temp:
            state=Path(temp); directory=state/'timeline_124';directory.mkdir()
            for start,end,content in [(100000,103600,'42 0\n43 5\n'),(100000,104000,'42 9\n'),(103600,107200,'43 2\n')]:
                with gzip.open(directory/f'{end}.gz','wt',encoding='utf-8') as f:
                    f.write(f'v1 {start} {end}\n'+content)
            r=sales_timeline(state,124,42,110000)
            self.assertEqual(r['intervals'],[[100000,103600,0]])
            self.assertTrue(r['warnings'])
            self.assertEqual(r['legacyHourly'],[])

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
