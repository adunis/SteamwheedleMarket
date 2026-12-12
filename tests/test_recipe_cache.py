"""Check warm profession reads and live inventory against the addon Lua."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parents[1] / "Crafting"


class RecipeCacheTests(unittest.TestCase):
    def test_long_list_reopens_without_schematic_reads(self):
        lua = LuaRuntime()
        source = (ROOT / "Recipes.lua").read_text(encoding="utf-8")
        lua.execute("assert(loadstring(...))", source)
        lua.execute("""
            events={};reads=0;learned=true
            ns={currentProfession="Engineering",On=function(k,v)events[k]=v end}
            function ProfessionName()return ns.currentProfession end
            function BasicReagentType()return 1 end
            C_TradeSkillUI={
              GetRecipeInfo=function(id)return {name="Part "..id,learned=learned}end,
              GetRecipeSchematic=function(id)
                reads=reads+1
                if id==999 and not available then return nil end
                return {outputItemID=id+1000,reagentSlotSchematics={
                  {reagentType=1,quantityRequired=2,reagents={{itemID=5}}}}}
              end}
        """)
        lua.execute(source[source.index("local recipeCache ="):source.index("-- What happened the last time")] + """
            for pass=1,3 do
                for id=1,300 do
                    local rec,_,cached=ReadRecipe(id)
                    assert(rec.o==id+1000 and cached==(pass>1))
                end
            end
            assert(reads==300)
            learned=false;local _,known=ReadRecipe(1);assert(not known and reads==301)
            events.NEW_RECIPE_LEARNED();ReadRecipe(1);assert(reads==302)
            assert(ReadRecipe(999)==nil);available=true;assert(ReadRecipe(999).o==1999)
        """)
        tags = (ROOT / "ProfessionTags.lua").read_text(encoding="utf-8")
        lua.execute("assert(loadstring(...))", tags)
        lua.execute(tags[tags.index("local bagRequirements ="):tags.index("local function LiveRecipeInfo")] + """
            function BagItemCount(id) return stock end
            local info={learned=true}
            reads=0;stock=10;assert(LiveBagCrafts(1,info)==5)
            stock=6;assert(LiveBagCrafts(1,info)==3 and reads==1)
            events.SKILL_LINES_CHANGED();assert(LiveBagCrafts(1,info)==3 and reads==2)
        """)
