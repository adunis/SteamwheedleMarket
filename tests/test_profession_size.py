"""Exercise the actual resize ticker with a moving profession window."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime


class ProfessionSizeTests(unittest.TestCase):
    def setUp(self):
        self.lua = lua = LuaRuntime()
        lua.execute("""
            ns={db={settings={}},On=function()end,Listen=function()end}
            InCombatLockdown=function()return false end
            function widget(w,h)
                return {w=w,h=h,shown=true,
                  GetWidth=function(s)return s.w end,GetHeight=function(s)return s.h end,
                  SetWidth=function(s,w)s.w=w end,SetHeight=function(s,h)s.h=h end,
                  IsShown=function(s)return s.shown end,GetEffectiveScale=function()return 1 end,
                  GetTop=function(s)return s.top or 850 end,GetLeft=function(s)return s.left end}
            end
            UIParent=widget(1440,900)
            pf=widget(850,600)
            ProfessionsFrame=pf
            pf.CraftingPage=widget(850,600)
            list=widget(400,500)
            pf.CraftingPage.RecipeList=list
            pf.CraftingPage.SchematicForm=widget(400,500)
        """)
        source = (Path(__file__).resolve().parents[1] / "Crafting/ProfessionSize.lua").read_text(encoding="utf-8")
        lua.execute('assert(loadstring(...))("SteamwheedleMarket",ns)', source)
        lua.execute("ns.ProfSize.Grip=function()end")

    def test_width_stays_fixed_across_layout_passes(self):
        self.lua.execute("""
            local ps=ns.ProfSize
            for _,left in ipairs({40,450,500,530,350,100}) do
                pf.left=left
                pf.top=620+left
                ps.Apply()
                assert(pf.w==1070 and list.w==620 and pf.h==700)
            end
            list.shown=false
            ps.Apply()
            assert(pf.w==1070)
            list.shown=true
            ns.db.settings.profSize={320,100}
            ps.Apply()
            assert(pf.w==1170 and list.w==720)
            UIParent.w=1100
            ps.Apply()
            assert(pf.w==980)
            UIParent.w=1440
            ps.Apply()
            assert(pf.w==1170)
            ns.db.settings.profResize=false
            ps.Apply()
            assert(pf.w==850 and list.w==400)
        """)

    def test_first_visible_layout_and_fast_reopen(self):
        self.lua.execute("""
            local ps=ns.ProfSize
            local queue,limits={},{}
            C_Timer={NewTicker=function() return {} end,
                After=function(t,f) table.insert(t==0 and queue or limits,f) end}
            ns.SafeCall=function(_,f,...) return pcall(f,...) end
            pf.alpha=0.8
            function pf:GetAlpha() return self.alpha end
            function pf:SetAlpha(a) self.alpha=a end
            ps.BeginOpen(pf)
            assert(pf.alpha==0 and pf.w==1070)
            pf.CraftingPage.shown=false
            table.remove(queue,1)()
            assert(pf.alpha==0 and pf.w==1070)
            ps.EndOpen()
            assert(pf.alpha==0.8)
            pf.CraftingPage.shown=true
            ps.BeginOpen(pf)
            limits[1]()
            table.remove(queue,1)()
            assert(pf.alpha==0)
            table.remove(queue,1)()
            pf.w=850
            table.remove(queue,1)()
            assert(pf.alpha==0.8 and pf.w==1070)
            list.shown=false
            ps.BeginOpen(pf)
            limits[3]()
            assert(pf.alpha==0.8)
            ns.db.settings.profResize=false
            ps.BeginOpen(pf)
            assert(pf.alpha==0.8 and #limits==3)
        """)
