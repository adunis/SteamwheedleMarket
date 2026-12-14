"""Run material recommendations, bag grouping and auction rows in Lua 5.1."""
from pathlib import Path
import unittest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]


class CraftGroupTests(unittest.TestCase):
    def setUp(self):
        lua = self.lua = LuaRuntime()
        lua.execute("""
            function wipe(t) for k in pairs(t) do t[k]=nil end end
            function GetTime() return 100 end
            local events={}
            ns={db={settings={onlyLearned=true},known={["Hero-EU"]={},["Alt-EU"]={},["Other-US"]={[1]=true}}},
                Region=function()return "EU" end,CharKey=function()return "Hero-EU" end,
                ItemCounts=function()return 1 end,Tr=tostring,ItemName=tostring,
                Profit={SellValue=function()return 100,"Vendor" end},
                Actions={PostPrice=function()end},VendorSell=function()return 100 end}
            function ns.Listen(e,f) events[e]=events[e] or {};table.insert(events[e],f) end
            function ns.Fire(e) for _,fn in ipairs(events[e] or {}) do fn() end end
            function ns.RecipesUsing(id)
                if id==10 then return {{id=1},{id=2},{id=3}} end
                return {{id=4}}
            end
            function ns.GetRecipe(id) return {r={{1,id==4 and 11 or 10}}} end
            prices={500,300,250,140}
            profs={"Tailoring","Engineering","Alchemy","Alchemy"}
            function ns.Profit.Recipe(id)
                return {name="Reward"..id,sale=prices[id],lines={},prof=profs[id]}
            end
            mine=ns.db.known["Hero-EU"];alt=ns.db.known["Alt-EU"]
        """)
        src=(ROOT/"Crafting/Recipes.lua").read_text("utf8")
        lua.execute(src[src.index("function ns.RecipeCharacters()"):src.index("function ns.RecipeScopeMenu(")])
        for file in ("Crafting/MaterialUses.lua","Bags/BagData.lua","UI/SellPanel.lua"):
            src=(ROOT/file).read_text("utf8")
            if file=="UI/SellPanel.lua":
                src=src[:src.index("local function Build()")]
            lua.execute(src,"SteamwheedleMarket",lua.globals().ns)
        lua.execute("""
            B=ns.BagData
            function mat(id,n) return {id=id,name="Mat"..id,quality=1,vendor=100,count=n,bag=0,slot=n} end
            function B.Read() return {mat(10,2),mat(10,3),mat(11,1)},0,3 end
            function B.BagList() return {0} end
        """)

    def test_unknown_profession_unlearned_recipe_and_margin(self):
        self.lua.execute("""
            ns.db.skills={["Hero-EU"]={Engineering={300,300}}}
            local u=ns.Profit.Uses(10,true)
            assert(u.best and not u.pick and u.verdict=="VENDOR")
            assert(B.BadgeFor(mat(10,1)).key=="vendor")
            alt[2]=true;prices[2]=105;ns.Fire("RECIPES_UPDATED")
            assert(ns.Profit.Uses(10,true).verdict=="VENDOR")
            prices[2]=300;ns.Fire("PRICES_UPDATED")
            assert(B.AuctionGroup(mat(10,1),{})=="craft:Engineering")
            alt[2]=nil;ns.Fire("RECIPES_UPDATED")
            assert(B.AuctionGroup(mat(10,1),{})=="vendor")
        """)

    def test_best_known_profession_once_and_sell_panel(self):
        self.lua.execute("""
            alt[2]=true;mine[3]=true;mine[4]=true
            local groups,_,_,worth=B.Build("auction",true)
            assert(worth==600)
            assert(groups[4].def.title=="Craft with Alchemy")
            assert(groups[5].def.title=="Craft with Engineering")
            assert(#groups[5].items==1 and groups[5].items[1].count==5)
            local badge,prof=B.BadgeFor(mat(10,1))
            assert(badge.tag=="CRAFT" and prof=="Engineering")
            local rows=ns.SellPanel.Rows("Horde")
            assert(#rows==2 and rows[1].group=="craft")
            local sections=B.Build("auction",false,"engineering")
            assert(#sections[4].items==0 and #sections[5].items==2)
            B.HideGroup("auction","craft:Alchemy","Craft with Alchemy")
            assert(B.Build("auction",true)[4].def.key=="craft:Engineering")
        """)
