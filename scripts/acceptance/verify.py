"""Reject missing, unreadable, blank or unmatched probe files."""
import hashlib
import json
from pathlib import Path
import subprocess
from PIL import Image
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'widgets'))
from install import CARDS
sha=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
for folder in Path('evidence').iterdir():
    files=list(folder.glob('*.png'))
    expected=int((folder/'done.txt').read_text())
    assert len(files)==expected+(folder.name=='AVD') and expected>=400,(folder,expected,len(files))
    assert all(any(f'-{key}-' in p.name for p in files) for key in CARDS)
    for key in ('day','tomorrow'):
        for n in range(8):
            assert any(f'-{key}-{n}-' in p.name for p in files)
    rows=[]
    for file in sorted(files):
        with Image.open(file) as image:
            image.load()
            assert image.format=='PNG' and len(image.getcolors(1) or [])==0,file
            rows.append([file.name,image.width,image.height,hashlib.sha256(file.read_bytes()).hexdigest()])
    (folder/'manifest.json').write_text(json.dumps(dict(sha=sha,device=(folder/'device.txt').read_text(),
        frames=rows),ensure_ascii=False))
    print(sha,folder,len(rows))
