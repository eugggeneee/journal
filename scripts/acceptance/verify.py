"""Validate exact native capture manifest and image provenance. Never count plans as renders."""
import argparse, hashlib, json, subprocess
from collections import Counter
from pathlib import Path
from PIL import Image,ImageChops,ImageStat
from cases_v2 import KINDS,manifest
from configure_check import require_editor

def has_visible_content(image):
    # WidgetKit monochrome accessories may contain black ink on a transparent
    # backdrop. Dropping alpha would discard that legitimate system rendering.
    rgba=image.convert('RGBA')
    for shade in (64,192):
        background=Image.new('RGBA',rgba.size,(shade,shade,shade,255))
        background.alpha_composite(rgba)
        if max(ImageStat.Stat(background.convert('RGB')).stddev)>=1.:
            return True
    return False

def tinted_badge_proof(image,case):
    """Exercise Apple's worst case: both opaque color groups become white.

    We do not recreate or claim to capture SpringBoard's material. The actual
    production SwiftUI image supplies an alpha plane; the independent verifier
    checks that the outlined badge has transparent interior around an opaque
    icon/number and a distinct contour. A two-layer opaque badge fails this
    regardless of the RGB values in the source PNG.
    """
    compact=case['family'] in ('small','standby')
    pad,size=(12,27) if compact else (15,32)
    x=y=pad*2;diameter=size*2
    alpha=image.convert('RGBA').getchannel('A')
    if alpha.width<x+diameter or alpha.height<y+diameter:
        raise ValueError('missing native tint badge extent '+case['id'])
    center=(diameter-1)/2
    middle=[];contour=[]
    for j in range(diameter):
        for i in range(diameter):
            radius=((i-center)**2+(j-center)**2)**.5/diameter
            value=alpha.getpixel((x+i,y+j))
            if radius<=.35:middle.append(value)
            elif .40<=radius<=.50:contour.append(value)
    clear=sum(v<=20 for v in middle)/len(middle)
    glyph=sum(v>=170 for v in middle)/len(middle)
    rim=sum(v>=80 for v in contour)/len(contour)
    if clear<.40 or glyph<.015 or rim<.045:
        raise ValueError(f'flattened or empty native tint badge {case["id"]}: transparent={clear:.3f}, glyph={glyph:.3f}, contour={rim:.3f}')
    return dict(transparentInterior=round(clear,5),opaqueGlyph=round(glyph,5),visibleContour=round(rim,5))

def require_ui_budget(folder,count):
    d=json.loads((folder/'ui-budget.json').read_text())
    if (type(d.get('maxUiMs')) is not int or not 0<=d['maxUiMs']<4000 or d.get('deadlineMs')!=4000
            or type(d.get('steps')) is not int or d['steps']<count):
        raise ValueError('incomplete or blocked Android main-thread probe: '+str(d))
    return d

def bound_host_proof(folder):
    """Check that the actual captured binder child AND its composite display the expected pixels."""
    proof=json.loads((folder/'bound-proof.json').read_text())
    if (proof.get('states')!=['noGroup','showcase'] or proof.get('matchedVisibleLabels') is not True
            or proof.get('clockMs')!=1798005000000):
        raise ValueError('missing two-state Android Binder proof')
    with Image.open(folder/'bound-direct-reference.png') as ref, Image.open(folder/'bound-child.png') as child, Image.open(folder/'bound-host.png') as host:
        x,y,w,h=(proof[k] for k in ('childX','childY','width','height'))
        if (min(w,h)<50 or min(x,y)<0 or (w,h)!=child.size or child.size!=ref.size
                or x+w>host.width or y+h>host.height or not has_visible_content(ref)):
            raise ValueError('invalid bound host child extent or blank reference')
        for actual,label in [(child,'child'),(host.crop((x,y,x+w,y+h)),'host composition')]:
            # System-owned rounded corners, padding and edge masks may differ.
            # Excluding an 8% border still checks more than 70% of the canvas.
            dx,dy=max(1,int(w*.08)),max(1,int(h*.08))
            result=[]
            for shade in (64,192):
                def flattened(im):
                    bg=Image.new('RGBA',im.size,(shade,shade,shade,255));bg.alpha_composite(im.convert('RGBA'))
                    return bg.convert('RGB').crop((dx,dy,w-dx,h-dy))
                left,right=flattened(actual),flattened(ref)
                if not has_visible_content(right):raise ValueError('blank bound host interior')
                diff=ImageChops.difference(left,right)
                maximum=ImageChops.lighter(ImageChops.lighter(*diff.split()[:2]),diff.getchannel('B'))
                hist=maximum.histogram();result.append((max(ImageStat.Stat(diff).mean),sum(hist[49:])/sum(hist)))
            if any(mean>4 or outliers>.04 for mean,outliers in result):
                raise ValueError('stale or different Android bound '+label+' raster: '+str(result))
    return dict(fixture='showcase',clockMs=proof['clockMs'],cases=proof['states'],matchedVisibleLabels=True,
                referenceSha256=hashlib.sha256((folder/'bound-direct-reference.png').read_bytes()).hexdigest(),
                childSha256=hashlib.sha256((folder/'bound-child.png').read_bytes()).hexdigest(),
                hostSha256=hashlib.sha256((folder/'bound-host.png').read_bytes()).hexdigest())

def boundary_proof(case,row):
    """The native probe must report the projected value, not just draw a PNG."""
    verified={}
    for expected,actual in [('expectedReading','actualReading'),('expectedCache','actualCache'),
                            ('expectedDeviceDate','actualDeviceDate')]:
        if expected in case:
            value=row.get(actual)
            if type(value) is not type(case[expected]) or value!=case[expected]:
                raise ValueError('missing or wrong native '+actual+' for '+case['id'])
            verified[expected]=value
    if 'expectedMeaning' in case:
        expected=case['expectedMeaning']
        actual=row.get('actualMeaning')
        known={'title','reading','unit','hint','eyebrow','rowCount','statsCount'}
        if (type(expected) is not dict or not expected or
                any(type(k) is not str or (k not in known and not (k.startswith('row') and k[3:].isdigit())) for k in expected)
                or any(type(v) is not str for v in expected.values())
                or type(actual) is not dict or set(actual)!=set(expected)
                or any(type(v) is not str for v in actual.values()) or actual!=expected):
            raise ValueError('missing or wrong real native semantic copy for '+case['id'])
        verified['expectedMeaning']=actual
    if 'rowsContain' in case:
        expected=case['rowsContain'];actual=row.get('actualVisibleText')
        if type(expected) is not list or not expected or any(type(v) is not str or not v for v in expected) or type(actual) is not list or any(type(v) is not str for v in actual) or any(not any(token in visible for visible in actual) for token in expected):
            raise ValueError('missing real visible native text for '+case['id'])
        verified['expectedVisibleText']=expected
    return verified

def native_layout_proof(case,row):
    """Independently verify measurements recorded by actual SwiftUI Layout placement.

    Pure source assertions or a non-blank PNG cannot stand in for the ledger.
    Optional display details may be omitted on constrained accessibility
    surfaces, but the useful primary content and measured sibling bounds remain.
    """
    proof=row.get('layoutProof')
    if type(proof) is not dict:
        raise ValueError('missing native placement ledger: '+case['id'])
    flags=('required','modelHasReading','modelHasHint','modelHasRail','modelHasRows')
    required=case.get('requiresLayoutAudit')
    count=proof.get('count');roles=proof.get('roles');violations=proof.get('violations')
    legal={'head','reading','hint','rail','footer','actions','accessoryPrimary','accessoryContext',
           'eyebrow','title','gradeScale','refresh','changes','goal','row-label','row-secondary','row-detail','viewport','metricValue','unit'}
    if (type(required) is not bool or required!=(case['family']!='inline')
            or any(type(proof.get(k)) is not bool for k in flags)
            or proof['required']!=required or type(count) is not int or count<0
            or type(roles) is not list or any(type(r) is not str for r in roles)
            or len(set(roles))!=len(roles) or any(r not in legal and not ((r.startswith('row-') and r[4:].isdigit()) or (r.startswith('action-') and r[7:].isdigit())) for r in roles)
            or count<len(roles) or (count==0)!=(len(roles)==0)
            or type(violations) is not list or violations):
        raise ValueError('invalid native placement ledger: '+case['id'])
    # Tie the primary-readout claim to independent fixture expectations where
    # available, not only to a positive counter emitted by the renderer.
    expected_reading=case.get('expectedReading',case.get('expectedMeaning',{}).get('reading'))
    if expected_reading is not None and proof['modelHasReading']!=bool(expected_reading):
        raise ValueError('native readout presence contradicts fixture: '+case['id'])
    accessory=case['family'] in ('rect','circle')
    if required:
        must={'accessoryPrimary'} if accessory else {'viewport','head'}
        if case['family']=='rect':must.add('accessoryContext')
        if not accessory and proof['modelHasReading'] and case['kind']!='actions':must.add('reading')
        if (case['textScale']=='normal' and case['family'] in ('medium','large','xlPortrait','xlPad')
                and proof['modelHasRail']):must.add('rail')
        if case['textScale']=='normal' and not accessory:
            if proof['modelHasReading'] and case['family'] in ('medium','large','xlPortrait','xlPad'):
                must.add('metricValue')
            if proof['modelHasHint']:must.add('hint')
        needs_actions=(not accessory and case['kind']=='actions' and case['family'] in ('medium','large','xlPortrait','xlPad')
                       and proof['modelHasRows'])
        if count<=0 or not must<=set(roles) or (needs_actions and 'actions' not in roles and not any(r.startswith('row-') for r in roles)):
            raise ValueError('missing critical measured native region: '+case['id'])
    inline=row.get('inlineProof')
    if case['family']=='inline':
        keys=('actual','reading','unit','title')
        if (type(inline) is not dict or set(inline)!=set(keys)
                or any(type(inline[k]) is not str for k in keys)):
            raise ValueError('missing actual production inline copy: '+case['id'])
        reading=inline['reading']
        expected=(('Пара № '+reading if case['kind']=='actions' else ' '.join(v for v in (reading,inline['unit']) if v))
                  if reading else inline['title'])
        if not expected or inline['actual']!=expected or bool(reading)!=proof['modelHasReading']:
            raise ValueError('duplicated or wrong native inline copy: '+case['id'])
    elif inline is not None:
        raise ValueError('inline proof attached to a different native family: '+case['id'])
    return dict(layoutProof=proof,**({'inlineProof':inline} if inline is not None else {}))

def require_completed_apple_phase(folder):
    """A rejected render is diagnostic only, never a successful native proof."""
    if (folder/'failed.txt').exists() or (folder/'failed-cases').exists():
        raise ValueError('native phase contains rejected cases: '+str(folder))
    marker=folder/'done.txt'
    if not marker.is_file() or marker.read_text().strip()!='ok':
        raise ValueError('native phase has no successful completion marker: '+str(folder))


def verify(folder,revision):
    plans={row['id']:row for row in manifest(folder.name)}
    is_apple=folder.name in ('iPad','iPhone')
    if is_apple:require_completed_apple_phase(folder)
    required='SwiftUI-ImageRenderer' if is_apple else 'RemoteViews-applied'
    real=json.loads((folder/'rows.json').read_text())
    ids=[row['id'] for row in real]
    if set(plans)!=set(ids) or len(set(ids))!=len(ids):
        raise ValueError(f'{folder}: missing/duplicate/unexpected native cases {sorted(set(plans)^set(ids))[:6]}')
    evidence=[];fallback=Counter();hash_by={}
    for row in real:
        case=plans[row['id']]; name=case['id']+'.png'
        if row['renderer']!=required or row['png']!=name or row['kind']!=case['kind'] or row['family']!=case['family'] or row['locked']!=case['locked']:
            raise ValueError('wrong provenance '+name)
        with Image.open(folder/name) as image:
            image.load()
            if image.format!='PNG' or not has_visible_content(image):
                raise ValueError('blank or malformed capture '+name)
            w,h=case['width'],case['height']
            if is_apple:expected=(w*2,h*2)
            else:expected=(row['pixelWidth'],row['pixelHeight'])
            if image.size!=expected or abs(image.width/image.height-w/h)>.035:
                raise ValueError('wrong native aspect/extent '+name)
            digest=hashlib.sha256((folder/name).read_bytes()).hexdigest()
            hash_by[case['id']]=digest
            evidence.append(dict(id=case['id'],kind=case['kind'],family=case['family'],fixture=case['case'],settings=case['options'],renderMode=case['mode'],textScale=case['textScale'],pixels=image.size,sha256=digest,renderer=required))
            evidence[-1].update(boundary_proof(case,row))
            if is_apple:
                evidence[-1].update(native_layout_proof(case,row))
                if 'showsBackground' in case:evidence[-1]['showsBackground']=case['showsBackground']
                if 'snapshotAvailable' in case:evidence[-1]['snapshotAvailable']=case['snapshotAvailable']
                if case.get('requiresTintBadge'):evidence[-1]['tintBadgeAlpha']=tinted_badge_proof(image,case)
            if row.get('fallback'):fallback[case['kind']]+=1
    # Positive-and-negative controls: a non-empty timeline and no-data variant
    # must differ; two public kinds or all palettes cannot be a single fallback.
    for c in plans.values():
        if c['case']=='privateTwin' and hash_by[c['id']]!=hash_by[c.get('privacyBaseline',f"{c['kind']}-{c['family']}-dark")]:
            raise ValueError("changing private home data altered a protected surface: "+c['id'])
    for k in KINDS:
        if hash_by[f'{k}-palette-light']==hash_by[f'{k}-palette-amoled']:
            raise ValueError('palette config has no visible effect on '+k)
    if hash_by['now-daybar-0-0']==hash_by['now-phase-lesson'] or hash_by['now-phase-lesson']==hash_by['now-phase-after']:
        raise ValueError('confirmed no classes, current pair and finished day rendered identically')
    golden=json.loads((Path(__file__).resolve().parents[2]/'test/fixtures/widgets/v2/day-rail-geometry.json').read_text())
    if int((folder/'daybar.txt').read_text())!=len(golden['cases']):raise ValueError('native geometry was not checked')
    for name in ('russian-copy.txt','apple-truth.txt' if is_apple else 'android-truth.txt'):
        if not (folder/name).read_text().strip():raise ValueError('missing native content oracle: '+name)
    supplemental=[];host_proof=None
    if not is_apple:
        host_proof=bound_host_proof(folder);host_proof['uiBudget']=require_ui_budget(folder,len(evidence))
        if (folder/'action-resize.txt').read_text().strip()!='18 actual compact action resize checks':raise ValueError('missing compact native action resize proof')
        host_proof['actionResizeCases']=18
        for kind in KINDS:
            shot=folder/'configure'/(kind+'.png')
            require_editor(shot.with_suffix('.xml'),kind)
            with Image.open(shot) as im:
                im.load()
                if im.format!='PNG' or not has_visible_content(im):
                    raise ValueError('blank production configuration Activity: '+kind)
                supplemental.append(dict(id=kind+'-config-activity',kind=kind,family='configure',png='configure/'+shot.name,
                    fixture='showcase-system-clock',pixels=im.size,sha256=hashlib.sha256(shot.read_bytes()).hexdigest(),
                    renderer='AVD-Production-Configure-Activity'))
        for name in ('bound-host.png','probe-activity.png','binding.txt','android-truth.txt','appwidget.txt'):
            if not (folder/name).stat().st_size:raise ValueError('missing OS host evidence: '+name)
    out=dict(dayBarMeasurements=len(golden['cases']),sha=revision,device=(folder/'device.txt').read_text(),captureType=required,
             notTestedHere=['physical device','SpringBoard or Pixel Launcher','notification promotion or delivery'],captures=evidence,supplemental=supplemental,boundHostProof=host_proof,
             reportedTextFallbacks=dict(fallback))
    (folder/'manifest.json').write_text(json.dumps(out,ensure_ascii=False))
    return len(evidence)

if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('--root',type=Path,default=Path('evidence'));a.add_argument('devices',nargs='+',choices=('iPad','iPhone','pixel_6','pixel_tablet'));o=a.parse_args()
    rev=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
    for dev in o.devices:print(dev,verify(o.root/dev,rev),'native cases')
