"""Read-only local auction dashboard. Python 3, standard library only.
SavedVariables are parsed as data; no Lua is executed and no credentials are read.
"""
from __future__ import annotations
import argparse
import collections
import gzip
from functools import lru_cache
import json
import mimetypes
from pathlib import Path
import re
import threading
import time
import urllib.parse
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = Path(__file__).resolve().parent
ADDON = HERE.parent
WOW = ADDON.parents[2]
COMP = ADDON.parent / 'SteamwheedleMarket_Data' / 'Data.lua'


class LuaData:
    """Strict literal-table reader for WoW's serializer and companion tables."""
    token = re.compile(r'\s+|--[^\n]*|"(?:\\[\s\S]|[^"\\])*"|\'(?:\\[\s\S]|[^\'\\])*\'|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|[A-Za-z_][\w]*|[{}\[\]=,;.]')

    def __init__(self, text):
        self.text, self.pos, self.peeked = text, 0, None

    def take(self):
        if self.peeked is not None:
            v, self.peeked = self.peeked, None
            return v
        while self.pos < len(self.text):
            m = self.token.match(self.text, self.pos)
            if not m:
                raise ValueError(f'Unsupported Lua data at offset {self.pos}')
            self.pos = m.end()
            v = m.group()
            if not v.isspace() and not v.startswith('--'):
                return v
        return ''

    def peek(self):
        if self.peeked is None:
            self.peeked = self.take()
        return self.peeked

    def expect(self, value):
        if self.take() != value:
            raise ValueError('Malformed Lua data: expected ' + value)

    @staticmethod
    def string(s):
        b, i = bytearray(), 1
        escapes = {'n': '\n', 'r': '\r', 't': '\t', 'a': '\a', 'b': '\b', 'f': '\f', 'v': '\v'}
        while i < len(s) - 1:
            c = s[i]
            if c != '\\':
                b.extend(c.encode('utf-8')); i += 1; continue
            i += 1; c = s[i]
            if c.isdigit():
                m = re.match(r'\d{1,3}', s[i:]); b.append(int(m.group())); i += len(m.group())
            else:
                b.extend(escapes.get(c, c).encode('utf-8')); i += 1
        return b.decode('utf-8', errors='replace')

    def value(self):
        v = self.take()
        if v == '{':
            out, index = {}, 1
            while self.peek() != '}':
                if self.peek() == '[':
                    self.take(); key = self.value(); self.expect(']'); self.expect('='); item = self.value()
                elif re.fullmatch(r'[A-Za-z_]\w*', self.peek()) and self.peek() not in ('true', 'false', 'nil'):
                    key = self.take(); self.expect('='); item = self.value()
                else:
                    key, item = index, self.value(); index += 1
                if item is not None:
                    out[key] = item
                if self.peek() in (',', ';'):
                    self.take()
                elif self.peek() != '}':
                    raise ValueError('Malformed Lua table')
            self.take(); return out
        if v[:1] in ('"', "'"):
            return self.string(v)
        if v in ('true', 'false', 'nil'):
            return {'true': True, 'false': False, 'nil': None}[v]
        if re.fullmatch(r'-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?', v):
            return float(v) if any(c in v for c in '.eE') else int(v)
        raise ValueError('Only literal Lua data is allowed')

    @classmethod
    def read(cls, path, variable):
        text = path.read_text(encoding='utf-8-sig')
        m = re.search(re.escape(variable) + r'\s*=\s*\{', text)
        if not m:
            raise ValueError('Missing ' + variable)
        reader = cls(text); reader.pos = m.end() - 1
        return reader.value()


def values(t):
    return list(t.values()) if isinstance(t, dict) else []


def nums(s, sep=':'):
    try:
        return [float(v) for v in str(s).split(sep)] if s else []
    except ValueError:
        return []


def points(s):
    return [p for p in (nums(v) for v in str(s or '').split(',')) if len(p) >= 3]


def own_times(db, names, now):
    letters = collections.defaultdict(list)
    for e in values(db.get('ledger', {}).get('entries')):
        if e.get('sent', 0) > now - 30 * 86400 and e.get('kind') in ('sold', 'expired'):
            letters[e.get('item')].append(e)
    result = {}
    for item, posts in db.get('posts', {}).items():
        events = [(p['t'], 'post', p.get('q', 1)) for p in values(posts) if p.get('t', 0) > now - 30 * 86400]
        if not events:
            continue
        events += [(e['sent'], e['kind'], e.get('qty', 1)) for e in letters.get(names.get(item), [])]
        queue, returned, waited, units, sales = [], [], 0, 0, 0
        for stamp, kind, n in sorted(events, key=lambda e: (e[0], e[1] != 'post')):
            returned = [r for r in returned if r[0] >= stamp - 3 * 86400]
            queue = [r for r in queue if r[0] >= stamp - 14 * 86400]
            if kind == 'post':
                while n > 0 and returned:
                    r = returned[0]; k = min(n, r[1]); queue.append([r[0], k]); r[1] -= k; n -= k
                    if r[1] <= 0: returned.pop(0)
                if n: queue.append([stamp, n])
                queue.sort()
            else:
                took = 0
                while n > 0 and queue:
                    q = queue[0]; k = min(n, q[1]); n -= k; q[1] -= k; took += k
                    if kind == 'sold': waited += k * (stamp - q[0]); units += k
                    else: returned.append([q[0], k])
                    if q[1] <= 0: queue.pop(0)
                if kind == 'sold' and took: sales += 1
        if units >= 3 and sales >= 2:
            result[item] = {'hours': waited / units / 3600, 'units': units, 'sales': sales}
    return result


def competition(v, now):
    if len(v) < 4:
        return {'reason': 'Learning: waiting for hourly comparisons'}
    hours, hits, samples, stamp = v[:4]
    r = dict(watched=hours, hits=hits, samples=samples, timestamp=stamp)
    if now - stamp > 21600:
        r['reason'] = 'Stale competition data (over 6h old)'; return r
    if len(v) >= 8 and v[7] > 0:
        r.update(newHour=v[4]/v[7], competitiveHour=v[5]/v[7], newUnitsHour=v[6]/v[7], countHours=v[7])
    if hours < 12 or samples < 6:
        r['reason'] = 'Learning: needs 12 watched hours and 6 comparisons'
    elif hits < 3:
        r['reason'] = 'Too few competitive arrivals (needs 3)'
    else:
        r['hours'] = hours / hits
        r['interval'] = (f'~{hours/samples:.1f}h or less' if hours/hits <= hours/samples*1.25 else ('24h+' if hours/hits >= 24 else f'~{hours/hits:.1f}h'))
    return r


def deposit_info(db, item, faction):
    actual=db.get('depositsBy',{}).get(faction,{}).get(item,{}).get(2)
    if actual is None: actual=db.get('deposits',{}).get(faction,{}).get(item)
    if actual is not None:
        return {'deposit24': actual, 'depositEstimated': False, 'depositSource': 'Learned from the game (one unit, 24h)'}
    vendor=db.get('vendorSell',{}).get(item)
    if vendor is None: return {'deposit24': None, 'depositEstimated': True, 'depositSource': 'Unknown; check the item at the auction house'}
    if vendor==0: return {'deposit24': 1, 'depositEstimated': True, 'depositSource': '1 copper fallback for a known non-vendor item'}
    return {'deposit24':max(1,int(vendor*.3*(5 if faction=='Neutral' else 1)+.5)), 'depositEstimated':True, 'depositSource':'Estimated from vendor sell value; the game quote takes priority'}


@lru_cache(maxsize=8192)
def timeline_observation(path, modified, size, item):
    """Only the selected item's observation is cached, not every auction-house item."""
    with gzip.open(path, 'rt', encoding='utf-8-sig') as f:
        header=f.readline().split()
        if len(header)!=3 or header[0]!='v1': raise ValueError('Unknown timeline format')
        start,end=int(header[1]),int(header[2])
        if not 0 < end-start <= 10800: raise ValueError('Invalid comparison interval')
        prefix=str(item)+' '
        for line in f:
            if line.startswith(prefix):
                units=float(line.split()[1])
                if units < 0: raise ValueError('Invalid sales count')
                return [start,end,units]
    return None


def sales_timeline(state_dir, house, item, now):
    """Dated comparisons plus explicitly separate legacy profiles; no fabricated weekdays."""
    intervals=[]; warnings=[]
    directory=state_dir/f'timeline_{house}'
    for path in sorted(directory.glob('*.gz')):
        if not path.stem.isdigit() or int(path.stem) < now-28*86400: continue
        try:
            st=path.stat(); record=timeline_observation(str(path),st.st_mtime_ns,st.st_size,item)
            if record and record[1] <= now+300:
                if intervals and record[0] < intervals[-1][1]:
                    warnings.append('An overlapping comparison was excluded.'); continue
                intervals.append(record)
        except (OSError,ValueError,EOFError): warnings.append('An unreadable comparison was excluded.')
    # Existing hourly buckets are faded weights, not a reconstruction of actual weekdays.
    hourly=[]
    path=state_dir/f'hours_{house}.txt'
    if path.exists():
        with path.open(encoding='utf-8-sig') as f:
            for line in f:
                parts=line.split()
                if len(parts)>=49 and parts[0]==str(item):
                    v=[float(x) for x in parts[1:49]]
                    hourly=[{'hours':v[i], 'units':v[24+i]} for i in range(24)]; break
    # Dated daily totals can show the weekday, but they have UTC day boundaries.
    daily=[]
    path=state_dir/f'sales_{house}.txt'
    if path.exists():
        with path.open(encoding='utf-8-sig') as f:
            for line in f:
                parts=line.split()
                if len(parts)==4 and parts[0]==str(item) and int(parts[1])*86400 > now-8*86400:
                    daily.append({'day':int(parts[1]),'hours':float(parts[2]),'units':float(parts[3])})
    return dict(intervals=intervals, legacyHourly=hourly, legacyDaily=daily,
                daysKept=28,warnings=sorted(set(warnings)))


def hourly_profiles(state_dir, house):
    """Item-only weighted UTC hourly observations, read once for the market table."""
    path = state_dir / f'hours_{house}.txt'
    profiles = {}
    if path.exists():
        with path.open(encoding='utf-8-sig') as f:
            for line in f:
                parts = line.split()
                if len(parts) != 49: continue
                try:
                    v = [float(x) for x in parts[1:]]
                    if all(0 <= x < float('inf') for x in v):
                        profiles[int(parts[0])] = v
                except ValueError: continue
    return profiles


class Store:
    def __init__(self):
        self.cache, self.datasets = {}, {}
        self.lock = threading.RLock()

    def read(self, path, variable):
        st = path.stat(); stamp = (st.st_mtime_ns, st.st_size)
        old = self.cache.get(path)
        if old and old[0] == stamp:
            return old[1]
        data = LuaData.read(path, variable)
        # A concurrent WoW save must never turn a partial parse into a cached snapshot.
        after = path.stat()
        if (after.st_mtime_ns, after.st_size) != stamp:
            raise ValueError('Data is being saved; refresh again in a moment')
        self.cache[path] = (stamp, data)
        return data

    def accounts(self):
        return sorted((WOW / 'WTF' / 'Account').glob('*/SavedVariables/SteamwheedleMarket.lua'), key=lambda p: p.stat().st_mtime, reverse=True)

    def meta(self):
        accounts = []
        for p in self.accounts():
            db = self.read(p, 'GoldCraftForeverDB')
            mapping = dict((f, int(i)) for f, i in re.findall(r'(\w+)=(\d+)', db.get('settings', {}).get('blizzHouses', '')))
            accounts.append(dict(id=p.parents[1].name, chars=list(db.get('inventory', {})), saved=p.stat().st_mtime,
                                 markets=sorted(set(db.get('prices', {})) | set(db.get('scans', {}))), mapping=mapping))
        comp = self.read(COMP, 'SteamwheedleMarketData') if COMP.exists() else {}
        return dict(accounts=accounts, houses=[dict(id=k, name=v.get('name'), faction=v.get('faction'), t=v.get('t')) for k,v in comp.get('houses', {}).items()], companionMade=comp.get('made'), now=time.time())

    def dataset(self, account, market, house, source):
        paths = {p.parents[1].name: p for p in self.accounts()}
        if account not in paths: raise ValueError('Select a saved account')
        if source not in ('combined', 'game', 'companion'): raise ValueError('Unknown source')
        path = paths[account]
        db = self.read(path, 'GoldCraftForeverDB')
        comp = self.read(COMP, 'SteamwheedleMarketData') if COMP.exists() else {}
        h = comp.get('houses', {}).get(house, {})
        if h and h.get('faction') != market.split(':')[-1]: raise ValueError('Companion house must match the selected faction')
        now = time.time()
        key = (account, market, house, source, self.cache[path][0], self.cache.get(COMP, (None,))[0], int(now // 60))
        if key in self.datasets: return self.datasets[key]
        recipes_data = self.read(ADDON/'Data'/'RecipeData.lua', 'ns.RecipeData')
        names = dict(db.get('names', {})); recipes = {}
        for prof, records in recipes_data.items():
            if not isinstance(records, dict): continue
            for rid, v in records.items():
                mats = v.get(6, {})
                recipes[rid] = dict(n=v.get(1), o=v.get(2), q1=v.get(3, 1), p=prof,
                                    r={mats[i]: mats.get(i+1, 1) for i in range(1, len(mats)+1, 2)})
                if v.get(2) and v.get(1): names.setdefault(v[2], v[1])
        for rid, rec in db.get('recipes', {}).items():
            if isinstance(rec, dict): recipes[rid] = rec
        game = db.get('prices', {}).get(market, {})
        live = db.get('live', {}).get(market, {})
        scan = db.get('scans', {}).get(market, {})
        cp = h.get('p', {})
        counts = collections.Counter()
        snapshot = ADDON/'companion'/'state'/f'snapshot_{house}.txt'
        if source != 'game' and snapshot.exists():
            with snapshot.open() as f:
                for line in f:
                    fields = line.split()
                    if len(fields) == 5 and fields[0] != 't': counts[int(fields[1])] += 1
        ids = (set(game) | set(live)) if source == 'game' else set(cp) if source == 'companion' else set(game) | set(live) | set(cp)
        own = own_times(db, names, now)
        hourly = hourly_profiles(ADDON/'companion'/'state', house) if source != 'game' else {}
        rows, by_id = [], {}
        for item in ids:
            gp, gt, gsource = game.get(item, {}), scan.get('t', 0), 'In-game scan'
            if live.get(item, {}).get('t', 0) > gt:
                gp, gt, gsource = live[item], live[item]['t'], 'In-game search'
            cv = nums(cp.get(item)); ct = cv[3] if len(cv) >= 4 else 0
            use_comp = source != 'game' and cv and (source == 'companion' or ct > gt or not gp)
            price, listed, depth, stamp = (cv[0], cv[2], cv[1], ct) if use_comp else (gp.get(1), gp.get(3), gp.get(2), gt)
            bp = nums(h.get('s', {}).get(item))
            sp = [p for p in points(db.get('sales', {}).get(market, {}).get(item)) if p[0] > now - 7*86400]
            gu, gh = sum(p[2] for p in sp), sum(p[1] for p in sp)
            bu, bh = (bp[0], bp[1]) if len(bp) >= 2 else (0, 0)
            use_rate_comp = source != 'game' and bh >= 12
            u, hours = (bu, bh) if use_rate_comp else ((gu, gh) if source != 'companion' else (0, 0))
            per_day = u / hours * 24 if hours >= (12 if use_rate_comp else 2) else None
            # Match the addon's conservative cap at its saved in-game listed stock.
            cap = game.get(item, {}).get(3)
            capped = per_day is not None and cap and per_day > cap
            if capped: per_day = cap
            trust = 'low'
            if use_rate_comp:
                if bh >= 72 and len(bp) >= 4 and bp[2] >= 3 and bu >= 20 and 0 <= bp[3] <= .5: trust = 'high'
                elif bh >= 24 and bu >= 5: trust = 'medium'
            rp = competition(nums(h.get('rp', {}).get(item)), now) if source != 'game' else {'reason': 'Select companion or combined data for repost tracking'}
            usual_v = nums(h.get('u', {}).get(item))
            usual = usual_v[0] if usual_v and source != 'game' else None
            gap = bool(use_rate_comp and bh >= 24 and bu >= 5 and per_day >= 3 and ((listed is not None and listed < per_day*.5) or (usual and price and price > usual*1.25)))
            row = dict(id=item, name=names.get(item, f'Item #{item}'), price=price, depth=depth, listed=listed,
                source='Companion' if use_comp else gsource, timestamp=stamp, stale=not stamp or now-stamp>db.get('settings',{}).get('staleHours',24)*3600,
                gamePrice=gp.get(1), gameTime=gt, companionPrice=cv[0] if cv else None, companionTime=ct,
                perDay=per_day, rateSource='Companion' if use_rate_comp else 'In-game scan estimate', rateHours=hours, sold=u, trust=trust, capped=bool(capped),
                gamePerDay=gu/gh*24 if gh else None, gameHours=gh, companionPerDay=bu/bh*24 if bh else None, companionHours=bh,
                own=own.get(item), unitHours=own[item]['hours'] if item in own else (24/per_day if per_day else None),
                repost=rp, newHour=rp.get('newHour'), competitiveHour=rp.get('competitiveHour'), usual=usual, gap=gap)
            listing_count = (cv[4] if len(cv) >= 5 else counts.get(item)) if source != 'game' else None
            row.update(totalListings=listing_count, refresh24=rp.get('newHour')*24/listing_count if listing_count and rp.get('newHour') is not None else None,
                       stockDays=listed/per_day if listed is not None and per_day else None)
            row.update(deposit_info(db,item,market.split(':')[-1]))
            row['vendorSell']=db.get('vendorSell',{}).get(item)
            row['hourlyProfile'] = hourly.get(item)
            cost=db.get('costs',{}).get(item,{}).get('c')
            row['costBasis']=cost
            row['margin']=price*(.85 if market.endswith(':Neutral') else .95)-cost if price is not None and cost is not None else None
            rows.append(row); by_id[item] = row
        known_by = collections.defaultdict(list)
        for char, known in db.get('known', {}).items():
            for rid in known: known_by[rid].append(char)
        crafts = []
        for rid, chars in known_by.items():
            rec = recipes.get(rid)
            if not rec: continue
            output = rec.get('o'); out = by_id.get(output, {}); mats = []
            cost, complete = 0, True
            for mid, qty in rec.get('r', {}).items():
                unit = by_id.get(mid, {}).get('price')
                mats.append(dict(id=mid, name=names.get(mid, f'Item #{mid}'), qty=qty, unit=unit))
                if unit is None: complete = False
                else: cost += unit*qty
            quantity = (rec.get('q1', 1)+rec.get('q2', rec.get('q1', 1)))/2
            net = out.get('price')*quantity*(.85 if market.endswith(':Neutral') else .95) if out.get('price') else None
            crafts.append(dict(id=rid, name=rec.get('n', f'Recipe #{rid}'), prof=rec.get('p'), outputID=output, qty=quantity, chars=chars,
                               cost=cost if complete else None, sale=net, profit=net-cost if net is not None and complete else None,
                               perDay=out.get('perDay'), unitHours=out.get('unitHours'), newHour=out.get('newHour'), materials=mats,
                               mode='Market-price estimate', timestamp=max(scan.get('t',0), h.get('t',0))))
            crafts[-1].update(deposit_info(db,output,market.split(':')[-1]))
        exports = db.get('webDashboard', {})
        exact = {}
        for snap in values(exports.get('crafts')):
            for r in values(snap.get('rows')):
                if r.get('sellAt') != market.split(':')[-1]: continue
                if r.get('id') not in exact or snap.get('t',0) > exact[r['id']][0]: exact[r['id']] = (snap['t'],r)
        for r in crafts:
            if r['id'] in exact:
                stamp, e = exact[r['id']]
                materials=[dict(m, name=names.get(m.get('id'),f"Item #{m.get('id')}")) for m in values(e.get('materials'))]
                r['gameSnapshot'] = dict(timestamp=stamp, cost=e.get('costBuy'), sale=e.get('sale'), profit=e.get('profitBuy'), batch=e.get('batch'), perDay=e.get('perDay'), ownHours=e.get('ownHours'),materials=materials,deposit24=e.get('deposit24'),depositEstimated=e.get('depositEstimated'))
        auctions=[]
        for snap in values(exports.get('auctions')):
            if snap.get('market') != market: continue
            for r in values(snap.get('rows')):
                a=dict(r); item=by_id.get(r.get('id'),{})
                a.update(name=names.get(r.get('id'),f"Item #{r.get('id')}"), char=snap.get('char'), timestamp=snap.get('t'), newHour=item.get('newHour'), interval=item.get('repost',{}).get('interval'))
                auctions.append(a)
        ledger = sorted(values(db.get('ledger',{}).get('entries')), key=lambda e:e.get('sent',e.get('t',0)), reverse=True)
        posts=[]
        for item, plist in db.get('posts',{}).items():
            for v in values(plist):
                if v.get('h')==market.split(':')[-1]: posts.append(dict(v,id=item,name=names.get(item,f'Item #{item}')))
        result=dict(account=account, market=market, house=house, source=source, now=now, saved=path.stat().st_mtime,
            scan=scan, companionTime=h.get('t'), companionMade=comp.get('made'), rows=rows, crafts=crafts, auctions=auctions,
            ledger=ledger, posts=sorted(posts,key=lambda p:p.get('t',0),reverse=True), characters=list(db.get('inventory',{})),
            auctionSnapshots=[dict(t=s.get('t'),char=s.get('char'),market=s.get('market'),count=len(s.get('rows',{}))) for s in values(exports.get('auctions'))],
            notes=['In-game scans and auction snapshots update on /reload or logout.', 'Companion prices refresh from its downloaded files; click Refresh or leave auto-refresh on.',
                   'Estimated sales are inferred from snapshots, not confirmed purchases. Your mail-based sales are shown separately.',
                   'Crafting market estimates use auction prices and the house cut; saved in-game calculations include addon sourcing rules.'])
        if len(self.datasets)>8: self.datasets.clear()
        self.datasets[key]=result
        return result

    def detail(self, account, market, house, source, item):
        data=self.dataset(account,market,house,source)
        path=next(p for p in self.accounts() if p.parents[1].name==account)
        db=self.read(path,'GoldCraftForeverDB'); comp=self.read(COMP,'SteamwheedleMarketData') if COMP.exists() else {}
        h=comp.get('houses',{}).get(house,{})
        listings=[]
        for part in db.get('listings',{}).get(market,{}).get('items',{}).get(item,'').split(';'):
            f=part.rsplit(':',3)
            if len(f)==4:
                listings.append(dict(seller=f[0],price=float(f[1]),qty=int(f[2]),band=f[3]))
        companion_listings=[]
        snapshot=ADDON/'companion'/'state'/f'snapshot_{house}.txt'
        if snapshot.exists():
            with snapshot.open() as f:
                for line in f:
                    fields=line.split()
                    if len(fields)==5 and fields[0]!='t' and fields[1]==str(item):
                        companion_listings.append(dict(auctionID=fields[0],price=int(fields[2]),qty=int(fields[3]),band=fields[4]))
        return dict(item=next((r for r in data['rows'] if r['id']==item),None),history=points(db.get('history',{}).get(market,{}).get(item)),
            timeline=sales_timeline(ADDON/'companion'/'state',house,item,time.time()),
            gameListings=listings, gameListingTime=db.get('listings',{}).get(market,{}).get('t'),
            companionListings=sorted(companion_listings,key=lambda r:r['price']), sales=points(db.get('sales',{}).get(market,{}).get(item)),
            hourly=nums(h.get('hi',{}).get(item) or h.get('hp'),','), hourlyScope='item' if item in h.get('hi',{}) else 'whole house',
            buyTime=nums(h.get('bt',{}).get(item)), posts=[p for p in data['posts'] if p['id']==item])


STORE=Store()


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        # Loopback only; do not make local saved data accessible to other origins.
        if self.headers.get('Host','').split(':')[0] not in ('127.0.0.1','localhost'):
            self.send_error(403); return
        parsed=urllib.parse.urlparse(self.path); q=urllib.parse.parse_qs(parsed.query)
        try:
            if parsed.path.startswith('/api/'):
                with STORE.lock:
                    if parsed.path=='/api/meta': result=STORE.meta()
                    elif parsed.path in ('/api/data','/api/item'):
                        args=[q.get(k,[''])[0] for k in ('account','market','house','source')]; args[2]=int(args[2] or 0)
                        result=STORE.detail(*args,int(q.get('id',['0'])[0])) if parsed.path=='/api/item' else STORE.dataset(*args)
                    else: self.send_error(404); return
                payload=json.dumps(result,ensure_ascii=False,allow_nan=False).encode('utf-8'); content='application/json; charset=utf-8'
            else:
                name={'/':'index.html','/index.html':'index.html','/app.js':'app.js','/style.css':'style.css','/sales-timeline.js':'sales-timeline.js'}.get(parsed.path)
                if not name: self.send_error(404); return
                payload=(HERE/name).read_bytes(); content=mimetypes.guess_type(name)[0] or 'text/plain'
                content+='; charset=utf-8'
            self.send_response(200)
            self.send_header('Content-Type',content); self.send_header('Content-Length',str(len(payload)))
            self.send_header('Cache-Control','no-store'); self.send_header('X-Content-Type-Options','nosniff')
            self.send_header('Content-Security-Policy',"default-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self'; img-src 'self' data:; frame-ancestors 'none'")
            self.end_headers(); self.wfile.write(payload)
        except (ValueError,OSError,KeyError) as e:
            body=json.dumps({'error':str(e)}).encode()
            self.send_response(503); self.send_header('Content-Type','application/json'); self.send_header('Content-Length',str(len(body))); self.end_headers(); self.wfile.write(body)


def main():
    parser=argparse.ArgumentParser(); parser.add_argument('--port',type=int,default=8765); parser.add_argument('--open',action='store_true')
    args=parser.parse_args(); url=f'http://127.0.0.1:{args.port}'
    try: server=ThreadingHTTPServer(('127.0.0.1',args.port),Handler)
    except OSError:
        try:
            with urllib.request.urlopen(url+'/api/meta',timeout=5) as response:
                existing=json.load(response)
            if 'accounts' in existing and 'houses' in existing:
                if args.open: webbrowser.open(url)
                print('Dashboard is already running: '+url); return
        except (OSError,ValueError): pass
        raise SystemExit(f'Port {args.port} is occupied by another app. Choose --port with a different number.')
    if args.open: webbrowser.open(url)
    print('Steamwheedle dashboard: '+url,flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()


if __name__=='__main__': main()
