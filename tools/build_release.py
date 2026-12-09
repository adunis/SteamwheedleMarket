"""Build a clean install ZIP from tracked runtime files, never local user data."""
import re
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = {'Bags', 'Characters', 'Core', 'Crafting', 'Data', 'Disenchant',
           'Locales', 'Market', 'Media', 'Reports', 'Sharing', 'UI'}
FILES = {'SteamwheedleMarket.toc', 'Bindings.xml', 'LICENSE', 'NOTICE',
         'README.md', 'CHANGELOG.md', 'API.md', 'companion/SteamwheedleMarketData.exe',
         'dashboard/Open Dashboard.cmd', 'dashboard/README.md', 'dashboard/app.js',
         'dashboard/index.html', 'dashboard/sales-timeline.js', 'dashboard/server.py',
         'dashboard/style.css'}


def build():
    tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=ROOT).decode().split('\0')
    files = sorted(p for p in tracked if p in FILES or
                   (p.split('/')[0] in RUNTIME and Path(p).suffix.lower() in {'.lua', '.xml', '.tga', '.blp', '.png', '.ttf', '.ogg'}))
    toc = (ROOT / 'SteamwheedleMarket.toc').read_text(encoding='utf-8')
    for line in toc.splitlines():
        if line.strip() and not line.startswith('#'):
            assert line.strip().replace('\\', '/') in files, 'Missing TOC file: ' + line
    assert FILES.issubset(files), 'Missing release file'
    version = re.search(r'^## Version: (.+)$', toc, re.M).group(1).strip()
    out = ROOT / 'dist' / f'SteamwheedleMarket-{version}.zip'
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for name in files:
            z.write(ROOT / name, 'SteamwheedleMarket/' + name)
    with zipfile.ZipFile(out) as z:
        assert z.testzip() is None
        assert all(n.startswith('SteamwheedleMarket/') for n in z.namelist())
        assert not any('settings.ini' in n or '/state/' in n or '/.git/' in n or '_backup' in n for n in z.namelist())
    print(f'{out}: {len(files)} files, {out.stat().st_size:,} bytes')


if __name__ == '__main__':
    build()
