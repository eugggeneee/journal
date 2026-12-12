"""Static project-site asset, fragment, metadata and stable-release validation."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urljoin, urlsplit
import json
import os
import re
import struct
import sys
from urllib.request import urlopen

PUBLIC = 'https://eugggeneee.github.io/journal/'
DIST = Path(__file__).resolve().parents[1] / 'dist'
PAGES = {'index.html':'','install.html':'install.html','help.html':'help.html'}
EXPECTED_OG = {'og:type':'website','og:site_name':'Journal','og:image':PUBLIC+'assets/journal-share.jpg','og:image:type':'image/jpeg','og:image:width':'1200','og:image:height':'630'}
class Page(HTMLParser):
    def __init__(self, path):
        super().__init__()
        self.links=[]; self.ids=set(); self.og={}; self.properties={}; self.canonical=[]
        self.feed(path.read_text())
    def handle_starttag(self, tag, attrs):
        values=dict(attrs)
        if 'id' in values: self.ids.add(values['id'])
        if tag in ('a','link','script','img','image','use','source'):
            for key in ('href','src','srcset'):
                if values.get(key):
                    self.links.append(values[key])
        if tag=='link' and values.get('rel')=='canonical': self.canonical.append(values.get('href'))
        if tag=='meta':
            if 'property' in values: self.og[values['property']]=values.get('content')
            if 'name' in values: self.properties[values['name']]=values.get('content')
svg_asset_paths=[]
for html in DIST.glob('*.html'):
    assert html.name in PAGES, html
pages={name:Page(DIST/name) for name in PAGES}
asset_paths=set(PAGES)
for name,route in PAGES.items():
    p=pages[name]
    assert p.canonical==[PUBLIC+route], (name,p.canonical)
    assert p.og['og:url']==PUBLIC+route
    assert all(p.og[k]==v for k,v in EXPECTED_OG.items())
    assert all(p.og[k] for k in ('og:description','og:image:alt','og:title'))
    assert p.properties['twitter:card']=='summary_large_image'
    for ref in p.links:
        u=urlsplit(urljoin(PUBLIC+route,ref))
        if u.netloc!='eugggeneee.github.io': continue
        assert u.path.startswith('/journal/'), (name,ref)
        path=unquote(u.path[len('/journal/'):]) or 'index.html'
        assert (DIST/path).is_file(), (name,ref,path)
        asset_paths.add(path)
        if u.fragment and path in pages:
            assert u.fragment in pages[path].ids, (name,ref)
for ref in re.findall(r'url\(([^)]+)\)',(DIST/'style.css').read_text()):
    ref=ref.strip("'\"")
    if not ref.startswith(('data:','#')):
        assert (DIST/ref).is_file(), ref
        asset_paths.add(ref)
raw=(DIST/'assets/journal-share.jpg').read_bytes()
assert raw.startswith(b'\xff\xd8')
i=2
while i<len(raw)-9:
    marker=raw[i+1]
    ln=int.from_bytes(raw[i+2:i+4],'big')
    if marker in (0xc0,0xc1,0xc2):
        ht,wd=struct.unpack('>HH',raw[i+5:i+9])
        assert (wd,ht)==(1200,630)
        break
    i+=ln+2
else: raise AssertionError('JPEG missing dimensions')
release=json.loads((DIST/'release.json').read_text())
assert re.fullmatch(r'v\d+\.\d+\.\d+(?:\.a[1-9]\d*)?',release['tag'])
gallery=json.loads((DIST/'gallery.json').read_text())
assert gallery['schema']=='journal-site-gallery/v1'
if os.environ.get('JOURNAL_REQUIRE_SITE_GALLERY')=='1':
    assert gallery['tag']==release['tag']
    assert re.fullmatch(r'[0-9a-f]{40}',gallery['commit'])
    assert len(gallery['palettes'])==20
generated=set()
for seed, variants in gallery['palettes'].items():
    assert gallery['tag']==release['tag'] and re.fullmatch(r'[0-9A-F]{6}',seed)
    assert set(variants)=={'light','dark'}
    for mode, entry in variants.items():
        assert set(entry['screens'])=={'home-default','schedule','grades'}
        assert len(entry['wordmark'])==7
        refs=list(entry['screens'].values())+entry['wordmark']
        assert len(set(refs))==10
        for path in refs:
            assert re.fullmatch(rf'assets/gallery/{seed}/{mode}/[\w-]+\.webp',path,re.ASCII),path
            with (DIST/path).open('rb') as image:
                head=image.read(12)
            assert head[:4]==b'RIFF' and head[8:]==b'WEBP',path
            generated.add(path)
if gallery['palettes']:
    assert len(generated)==400
    assert {p.relative_to(DIST).as_posix() for p in (DIST/'assets'/'gallery').glob('*/*/*.webp')}==generated
asset_paths.add('gallery.json')
feed=json.loads((DIST/'altstore.json').read_text())
app,=feed['apps']
assert app['bundleIdentifier']=='eugggeneee.journal'
latest=app['versions'][0]
assert latest['downloadURL']==release['ios'] and re.fullmatch(r'\d+\.\d+\.\d+',latest['version'])
assert re.fullmatch(r'\d+(?:\.\d+)*',str(latest['buildVersion']))
install=(DIST/'install.html').read_text()
assert 'https://altstore.io/#Downloads' in install and 'https://github.com/ImranR98/Obtainium/releases/latest' in install
js=(DIST/'site.js').read_text()
assert 'includePrereleases: false' in js and 'altstore-classic://source?url=' in js
if len(sys.argv)>1:
    origin=sys.argv[1].rstrip('/')+'/'
    for path in sorted(asset_paths|{'altstore.json','release.json','assets/journal-share.jpg'}):
        with urlopen(origin+path,timeout=8) as response:
            assert response.status==200, path
            if path.endswith('.jpg'):
                assert response.headers.get_content_type()=='image/jpeg',path
print(f'Validated {len(pages)} pages, {len(asset_paths)} local targets; stable {release["tag"]}; OG 1200×630.')
