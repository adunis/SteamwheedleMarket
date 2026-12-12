"""Exercise the actual resize ticker with a moving profession window."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime


class ProfessionSizeTests(unittest.TestCase):
    def test_width_stays_fixed_across_layout_passes(self):
        lua = LuaRuntime()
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
        lua.execute("""
            local ps=ns.ProfSize
            ps.Grip=function()end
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
