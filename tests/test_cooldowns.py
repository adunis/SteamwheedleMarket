"""Profession scans must not turn unavailable cooldown data into ready alerts."""
import unittest
from pathlib import Path
from lupa.lua51 import LuaRuntime


class CooldownTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime()
        self.lua.execute('''
            now=1000; time=function() return now end
            ready=true; foreign=false; ids={17187}; response=nil; calls=0; events=0
            ns={db={known={me={[17187]=true,[18560]=true}},cooldowns={me={[17187]=15400,[18560]=20000}}}}
            ns.On=function()end; ns.Listen=function()end
            ns.CharKey=function()return 'me'end
            ns.GetRecipe=function()return {cd=169200}end
            ns.Fire=function()events=events+1 end
            C_TradeSkillUI={GetAllRecipeIDs=function()return ids end,
              IsTradeSkillReady=function()return ready end,
              IsTradeSkillLinked=function()return foreign end,
              GetRecipeCooldown=function(id) calls=calls+1;assert(id==17187);return response end}
        ''')
        source = (Path(__file__).resolve().parents[1] / 'Crafting/Cooldowns.lua').read_text(encoding='utf-8')
        self.lua.execute('assert(loadstring(...))("SteamwheedleMarket",ns)', source)

    def test_missing_and_zero_keep_running_timer(self):
        self.lua.execute('''
            ns.Cooldowns.ReadOpenProfession()
            assert(ns.db.cooldowns.me[17187]==15400 and events==0)
            response=0; ns.Cooldowns.ReadOpenProfession()
            assert(ns.db.cooldowns.me[17187]==15400 and events==0)
            assert(ns.db.cooldowns.me[18560]==20000)
        ''')

    def test_real_remaining_time_replaces_stale_ready_value(self):
        self.lua.execute('''
            ns.db.cooldowns.me[17187]=1000
            response=14400;ns.Cooldowns.ReadOpenProfession()
            assert(ns.db.cooldowns.me[17187]==15400 and events==1)
        ''')

    def test_unready_foreign_or_missing_profession_is_ignored(self):
        self.lua.execute('''
            response=14400; ready=false;ns.Cooldowns.ReadOpenProfession()
            ready=true;foreign=true;ns.Cooldowns.ReadOpenProfession()
            foreign=false;ids={};ns.Cooldowns.ReadOpenProfession()
            assert(calls==0 and events==0)
            assert(ns.db.cooldowns.me[17187]==15400)
        ''')

    def test_api_error_cannot_erase_timer(self):
        self.lua.execute('''
            C_TradeSkillUI.GetRecipeCooldown=function()error('not available')end
            ns.Cooldowns.ReadOpenProfession()
            assert(ns.db.cooldowns.me[17187]==15400 and events==0)
        ''')
