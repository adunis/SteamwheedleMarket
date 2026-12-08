"""Run with Python + lupa; uses Lua 5.1, matching the addon's language level."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class TimingTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('ns = {}')
        self.lua.execute('(assert(loadstring(...)))("test", ns)', (ROOT/'Market/SalesTiming.lua').read_text(encoding='utf-8'))

    def test_calendar_and_observation_semantics(self):
        self.lua.execute('''
        local S=ns.SalesTiming
        assert(S.Date("2024-02-29")==20240229)
        assert(S.Date("2026-02-29")==nil)
        assert(S.Date("2026-13-01")==nil)
        assert(S.Date("")==nil)
        local timing={v=1,zone="Europe/Rome",slots={
            "20261206:7:23:0.5:0.5;20261207:1:0:0.5:0.5;",
            "20261207:1:1:1:1;", "20261207:1:2:1:1;"}}
        local slots=S.Prepare(timing,nil,nil)
        local r=S.Measure("1:8;2:0;3:4;",slots,23,2,nil)
        assert(r.cells[168].units==4 and r.cells[1].units==4)
        assert(r.cells[2].rate==0 and r.cells[4]==nil)
        assert(r.rate==16/3 and r.covered==3 and r.hours==2)
        assert(S.Measure("2:0;",slots,1,2,nil).rate==0)
        assert(S.Measure("2:0;",slots,1,3,nil).rate==nil)
        assert(S.Measure("1:8;",slots,23,24,1).rate==nil)
        local monday=S.Prepare(timing,20261207,20261207)
        r=S.Measure("1:8;2:0;3:4;",monday,0,1,1)
        assert(r.cells[168]==nil and r.cells[1].units==4 and r.rate==8)
        assert(next(S.Prepare({v=1,zone="UTC",slots=timing.slots}))==nil)
        ''')

    def test_peaks_require_coverage_and_repeated_dates(self):
        self.lua.execute('''
        local S=ns.SalesTiming
        local timing={v=1,zone="Europe/Rome",slots={
          "20261207:1:18:1:0.33333333;20261207:1:19:1:0.33333333;20261207:1:20:1:0.33333333;",
          "20261214:1:18:1:0.33333333;20261214:1:19:1:0.33333333;20261214:1:20:1:0.33333333;"}}
        local slots=S.Prepare(timing,nil,nil)
        local r=S.Measure("1:9;",slots,18,21,nil)
        assert(r.best and not r.best.repeated and r.best.index==19)
        r=S.Measure("1:9;2:9;",slots,18,21,nil)
        assert(r.best.repeated and S.Peak(r.best):find("Mon 18:00"))
        local fall=S.Prepare({v=1,zone="Europe/Rome",slots={"20261025:7:2:1:0.5;20261025:7:2:1:0.5;"}},nil,nil)
        r=S.Measure("1:10;",fall,2,3,nil)
        assert(r.rate==5 and r.cells[147].hours==2 and r.cells[147].dateCount==1)
        ''')

    def test_changed_lua_files_compile(self):
        for path in ['Market/SalesTiming.lua','UI/SalesTimingWindow.lua','UI/Tabs/MarketTab.lua','UI/AHTabs.lua']:
            self.lua.execute('assert(loadstring(...))', (ROOT/path).read_text(encoding='utf-8'))

    def test_window_build_filter_and_heatmap_with_mocked_wow(self):
        self.lua.execute('''
        local function noop() end
        local methods={}
        function methods:SetText(v) self.text=v end
        function methods:GetText() return self.text or "" end
        function methods:SetScript(k,v) self[k]=v end
        function methods:IsShown() return self.shown~=false end
        function methods:Show() self.shown=true end
        function methods:SetItems(v) self.items=v end
        local function frame()return setmetatable({},{__index=function(t,k)return methods[k] or noop end})end
        function methods:CreateTexture()return frame()end
        CreateFrame=frame; UISpecialFrames={};tinsert=table.insert
        SlashCmdList={};C_Timer={After=function(_,f)f()end};time=function()return 1000 end
        GameTooltip_Hide=noop
        ns.Widgets={Window=frame,FS=frame,EditBox=frame,Button=frame,ListView=frame}
        ns.db={settings={}};UnitFactionGroup=function()return "Horde"end
        ns.HOUSES={"Horde","Alliance","Neutral"}
        ns.ItemName=function(id)return "Item "..id end
        ns.MarketKey=function(h)return "EU:Normal:"..h end
        fixture={v=1,zone="Europe/Rome",latest=1000,slots={"20261207:1:18:1:1;"},items={[42]="1:5;",[43]="1:0;"}}
        ns.BlizzData={HouseFor=function()return {timing=fixture}end}
        ''')
        self.lua.execute('(assert(loadstring(...)))("test", ns)', (ROOT/'UI/SalesTimingWindow.lua').read_text(encoding='utf-8'))
        self.lua.execute('''
        local T=ns.SalesTimingWindow
        T.Show();assert(#T.cells==168 and #T.list.items==0)
        T.finish:SetText("19");T.Draw()
        assert(#T.list.items==1 and T.selected==42 and T.measure.rate==5)
        T.from:SetText("2026-12-08");T.Draw();assert(#T.list.items==0)
        T.from:SetText("2026-02-30");T.Draw();assert(T.note.text:find("does not exist"))
        T.Show(42,"Alliance")
        assert(T.selected==42 and T.search:GetText()=="42" and T.house=="Alliance")
        assert(#T.list.items==1 and T.list.items[1].rate==nil)
        assert(T.measure.cells[19].units==5 and T.from:GetText()=="")
        T.Show(999,"Horde")
        assert(T.selected==999 and #T.list.items==0 and T.note.text:find("No dated observations"))
        ''')


if __name__ == '__main__':
    unittest.main()
