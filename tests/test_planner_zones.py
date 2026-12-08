"""Exercise the actual zone-picker callbacks with minimal WoW widget stubs."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime


class ZonePickerTests(unittest.TestCase):
    def test_selection_and_result_visibility(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        source = (Path(__file__).resolve().parents[1]/'UI/AHTabs.lua').read_text(encoding='utf-8')
        lua.execute('assert(loadstring(...))', source)
        lua.execute('''
        local methods={}
        function methods:Hide() self.shown=false end
        function methods:Show() self.shown=true end
        function methods:IsShown() return self.shown end
        function methods:SetShown(v) self.shown=v end
        function methods:SetEnabled(v) self.enabled=v end
        function methods:SetText(v) self.text=v end
        function methods:GetFrameLevel() return 1 end
        function Frame() return setmetatable({shown=true},{__index=function(_,k)return methods[k] or function()end end})end
        function methods:CreateTexture() return Frame() end
        st={gold=8,minutes=60,focus="rep",bags=true}
        function PlanState()return st end
        Inset=Frame;FOCUS_TEXT={rep="Rep",favor="Favor"}
        buttons={};ns={Tr=function(v)return v end,Arrow=function()return "v"end,Print=function()end,Widgets={}}
        ns.Widgets.FS=Frame
        ns.Widgets.Button=function(_,_,label,click)local f=Frame();f.click=click;buttons[label]=f;return f end
        ns.Widgets.Check=function(_,label,get,set)
          local f=Frame();f.get=get;f.set=set;f.Refresh=function(self)self.checked=not not get()end;return f
        end
        ns.WritInvest={Zones=function()return {{map=1,name="A"},{map=2,name="B"},{map=3,name="C"}}end,
          FlightZones=function()return {[2]=true}end,
          Plan=function(options) lastOptions=options;return {picks=options.zones and not next(options.zones) and {} or {1}}end,
          Text=function()return "plan"end}
        T={investPage={}}
        for _,k in ipairs({"box","out","shop","pin","zonesBtn","gold","mins","focus","bags","note"})do T.investPage[k]=Frame()end
        T.investPage.out.edit=Frame()
        ''')
        start = source.index('-- the zones the planner may use:')
        end = source.index('function T.ShopPlan()', start)
        lua.execute(source[start:end])
        lua.execute('''
        local p=T.investPage
        T.ToggleZones()
        assert(p.zones:IsShown() and not p.out:IsShown())
        assert(not p.shop.enabled and not p.pin.enabled)
        for _,c in ipairs(p.zones.checks)do assert(c.checked)end
        p.zones.checks[2].set(false)
        assert(T.PlanZones()[1] and not T.PlanZones()[2] and T.PlanZones()[3])
        buttons.Done.click()
        assert(p.out:IsShown() and not p.zones:IsShown() and p.shop.enabled)
        assert(lastOptions.zones[1] and not lastOptions.zones[2])
        T.ToggleZones();buttons.None.click();buttons.Done.click()
        assert(lastOptions.zones and not next(lastOptions.zones) and not p.shop.enabled)
        T.ToggleZones();p.zones.checks[3].set(true);buttons.Done.click()
        assert(lastOptions.zones[3] and not lastOptions.zones[1])
        T.ToggleZones();buttons["Where I have flight paths"].click();buttons.Done.click()
        assert(lastOptions.zones[2] and not lastOptions.zones[3])
        T.ToggleZones();buttons["All zones"].click();buttons.Done.click()
        assert(lastOptions.zones==nil)
        T.ToggleZones();st.focus="favor";T.RunPlan()
        assert(not p.zones:IsShown() and p.out:IsShown() and lastOptions.zones==nil)
        ''')


if __name__ == '__main__':
    unittest.main()
