"""Reject missing, unreadable, blank or unmatched probe files."""
import hashlib
import json
from pathlib import Path
import subprocess
from PIL import Image
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'widgets'))
from install import CARDS
from prepare import samples

def check_circle(image):
    w,h=image.size
    assert w==h
    bg=image.getpixel((0,0))
    pixels=image.load()
    for y in range(h):
        for x in range(w):
            if (2*x+1-w)**2+(2*y+1-h)**2>w*w and pixels[x,y]!=bg:
                return False
    return True

def required(host):
    cases=json.loads(samples())
    school=cases["Нет сети"]
    locks={"day","tomorrow","first","remaining","bell","finish","countdown"}
    accessories=locks | {"deadline","add","addGrade","dueTomorrow","overdue"}
    if host=="AVD":
        yield "host-day.png"
        yield "emulator.png"
    for state,cards in cases.items():
        if host=="AVD" and state=="tinted": continue
        for key in cards:
            if state not in {"0","7"} and key not in school:
                continue
            for dark in ("true","false"):
                token=f"{key}-{state}"
                if host=="AVD":
                    for width in (96,180,320,400):
                        name=f"{token}-{width}-{dark}.png"
                        yield "fixture-"+name
                        if state=="7": yield "baseline-"+name
                        if key in locks and width<=180: yield "lock-"+name
                else:
                    families=["small","medium","large"]
                    if host=="iPad": families.append("xl")
                    if key in accessories: families.extend(["circle","inline","rect"])
                    for family in families:
                        yield f"{family}-{token}-{dark}.png"

sha=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
for folder in Path('evidence').iterdir():
    files=list(folder.glob('*.png'))
    expected=int((folder/'done.txt').read_text())
    assert len(files)==expected+(folder.name=='AVD') and expected>=400,(folder,expected,len(files))
    actual={file.name for file in files}
    needed=set(required(folder.name))
    assert actual==needed,(folder,sorted(actual^needed)[:10])
    rows=[]
    for file in sorted(files):
        with Image.open(file) as image:
            image.load()
            assert image.format=='PNG' and len(image.getcolors(1) or [])==0,file
            if file.name.startswith("circle-"):
                assert check_circle(image.convert("RGB")),file
            rows.append([file.name,image.width,image.height,hashlib.sha256(file.read_bytes()).hexdigest()])
    (folder/'manifest.json').write_text(json.dumps(dict(sha=sha,device=(folder/'device.txt').read_text(),
        frames=rows),ensure_ascii=False))
    print(sha,folder,len(rows))
