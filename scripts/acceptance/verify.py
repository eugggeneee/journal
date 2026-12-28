"""Validate exact native capture manifest and image provenance. Never count plans as renders."""
import argparse, hashlib, json, re, subprocess
from collections import Counter
from pathlib import Path
from PIL import Image,ImageChops,ImageStat
from cases_v2 import KINDS,MOTIFS,manifest
from configure_check import (require_editor,require_selected_motif,motif_control_point,motif_choice_point,editor_fixed_point,require_instance_changes,require_editor_activity)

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

def apple_refresh_proof(folder):
    receipt=(folder/'native-refresh.txt').read_text().strip()
    match=re.fullmatch(
        r'PASS ([1-9][0-9]*) independent real V2 native store assertions: revision isolation, legacy upgrade, clock rollback, cache migration, privacy, coherent read, epoch revocation\.',
        receipt,
    )
    if match is None:
        raise ValueError('missing independent native Apple widget refresh proof')
    return int(match.group(1))

def apple_activity_boundary_proof(folder):
    # The real native Foundation executable checks 9 typed freshness cases
    # and 57 exact live segment/deadline cases. This is not a displayed
    # ActivityKit session, and partial/historical output cannot pass this gate.
    raw=folder/'activity-boundary.txt'
    expected=[
        'PASS ActivityKit typed freshness: nil, future, 20-minute boundary, overflow',
        'PASS ActivityKit exact boundary: 57 assertions including half-open segments, revision, rollback, stale and fail-closed data',
    ]
    if raw.read_text().splitlines()!=expected:
        raise ValueError('missing or partial native Apple tracking boundary proof')
    return dict(typedFreshnessAssertions=9,boundaryAssertions=57,
                receiptSha256=hashlib.sha256(raw.read_bytes()).hexdigest())

def android_timer_typography_proof(folder):
    if (folder/'timer-typography.txt').read_text().strip()!='54 actual native timer typography checks':
        raise ValueError('missing native Android timer typography proof')
    return 54

def android_sync_proof(folder):
    """Require the actual native wrapper's fail/commit/retry ACK and Binder
    paint of the distinct new grade, alongside (not instead of) the matrix."""
    path=folder/'native-sync.json'
    proof=json.loads(path.read_text())
    registered=proof.get('registered');attempted=proof.get('attempted')
    if (type(registered) is not list or type(attempted) is not list
            or len(registered)<8 or any(type(i) is not int or i<=0 for i in registered+attempted)
            or len(set(registered))!=len(registered) or len(set(attempted))!=len(attempted)
            or sorted(registered)!=sorted(attempted)
            or type(proof.get('rejectedHost')) is not int or proof['rejectedHost'] not in registered):
        raise ValueError('incomplete registered Android sync targets')
    for key,expected in {'initialAck':True,'failedAck':False,'durableAfterFailure':True,
                         'retryAck':True,'expiredAck':False,'isolatedInstances':True,'isolatedMotifs':True,
                         'matchedVisibleAverage':True}.items():
        if proof.get(key) is not expected:
            raise ValueError('incorrect native Android sync receipt: '+key)
    width,height=proof.get('width'),proof.get('height')
    if (type(width) is not int or type(height) is not int or min(width,height)<50
            or proof.get('shownAverage')!='9,25'):
        raise ValueError('missing retried grade in Android sync receipt')
    image=folder/'native-sync-grade.png'
    with Image.open(image) as actual:
        actual.load()
        if actual.format!='PNG' or actual.size!=(width,height) or not has_visible_content(actual):
            raise ValueError('blank or malformed retried Android sync capture')
    return dict(registeredInstances=len(registered),attemptedInstances=len(attempted),
                initialAck=True,failedAck=False,durableAfterFailure=True,retryAck=True,
                expiredAck=False,isolatedInstances=True,isolatedMotifs=True,matchedVisibleAverage=True,shownAverage='9,25',
                receiptSha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                hostSha256=hashlib.sha256(image.read_bytes()).hexdigest())

def android_live_tracking_proof(folder):
    raw=folder/'live-tracking.json'
    r=json.loads(raw.read_text())
    for name in ('noAmbientStart','wrongEpochRejected','wrongSegmentRejected','anonymousTimer'):
        if r.get(name) is not True:raise ValueError('missing real live tracking invariant '+name)
    if any(type(r.get(k)) is not int for k in ('clockMs','segmentEndMs','checkAtMs')) or not (
            0<r['clockMs']<r['checkAtMs']<r['segmentEndMs'] and
            r['checkAtMs']-r['clockMs']==60_000 and r['segmentEndMs']-r['clockMs']==180_000):
        raise ValueError('incorrect native tracking bell or independent freshness boundary')
    for name in ('eligibleShape','promotionPermission','posted','promoted',
                 'promotionAllowedByManager','legacyColorizedControlAccepted'):
        if type(r.get(name)) is not bool:raise ValueError('missing real tracking capability '+name)
    # The disposable AVD grants ordinary notifications, not promotion. Require
    # the actual production request's modern shape, installed manifest/channel
    # and direct OS capability, regardless of the resulting promotion decision.
    for name in ('modernFieldsValid','manifestPromotionDeclared','ordinaryPermissionGranted',
                 'ordinaryNotificationsEnabled','legacyControlUnposted'):
        if r.get(name) is not True:raise ValueError('missing native tracking structural proof '+name)
    if (type(r.get('sdkInt')) is not int or r['sdkInt']<36 or not isinstance(r.get('buildId'),str)
            or not r['buildId'].strip() or type(r.get('channelImportance')) is not int
            or not 1<r['channelImportance']<=5 or r['promotionPermission']!=r['promotionAllowedByManager']):
        raise ValueError('inconsistent platform tracking capability')
    if not r['eligibleShape']:
        if not r['legacyColorizedControlAccepted'] or r.get('eligibilityReason')!='legacyFrameworkPolicy':
            raise ValueError('unexplained framework rejection of the modern tracking shape')
    elif r.get('eligibilityReason')!=('modernEligible' if r['promotionPermission'] else 'promotionDeniedBySystem'):
        raise ValueError('incorrect native tracking eligibility reason')
    if r.get('result')=='posted':
        if not (r['eligibleShape'] and r['promotionPermission'] and r['posted'] and
                all(r.get(k) is True for k in ('stopped','freshExtension','oldStopRejected','bellRevoked','epochRevoked'))):
            raise ValueError('missing actual native notification delivery/stop/revocation')
    elif r.get('result')=='platformUnavailable':
        if r['posted'] or r['promoted'] or (r['eligibleShape'] and r['promotionPermission']):
            raise ValueError('native tracking denial cannot replace an available platform test')
    else:raise ValueError('unrecognized native live tracking outcome')
    return dict(r,receiptSha256=hashlib.sha256(raw.read_bytes()).hexdigest())

def android_motif_editor_proof(folder):
    # The AVD actually opened the production Spinner, selected two values in
    # its dropdown, and exercised Cancel, OS Back and explicit Save. Verify
    # the real semantic UI dumps and native persisted instance maps again.
    bindings={}
    for line in (folder/'configure-ids.tsv').read_text().splitlines():
        bits=line.split('\t')
        if (len(bits)!=2 or bits[0] not in KINDS or bits[0] in bindings
                or not bits[1].isascii() or not bits[1].isdigit() or int(bits[1])<=0):
            raise ValueError('invalid bound editor instance identifier')
        bindings[bits[0]]=bits[1]
    if set(bindings)!=set(KINDS) or len(set(bindings.values()))!=len(KINDS):
        raise ValueError('missing distinct native editor instance bindings')
    before=folder/'editor-instances-before.xml'
    for name in ('editor-instances-after-cancel.xml','editor-instances-after-motif-cancel.xml','editor-instances-after-back.xml'):
        require_instance_changes(before,folder/name)
    activity_before=folder/'editor-save-before-activity.txt'
    activity_after=folder/'editor-save-after-activity.txt'
    require_editor_activity(activity_before,True)
    require_editor_activity(activity_after,False)
    if 'eugggeneee.journal' in (folder/'editor-save-crash-events.txt').read_text():
        raise ValueError('native editor crashed before its Save returned')
    require_instance_changes(before,folder/'editor-instances-after-save.xml',bindings['tasks'],'02')
    images={}
    with Image.open(folder/'configure/tasks.png') as initial:extent=initial.size
    for tag,label in (('cancel','Сплошной фон'),('back','02 · Орбита'),('save','02 · Орбита')):
        prefix='editor-motif-'+tag
        motif_control_point(folder/(prefix+'-control.xml'))
        motif_choice_point(folder/(prefix+'-choice.xml'),label)
        selected=folder/(prefix+'-selected.xml')
        require_selected_motif(selected,label)
        if tag in ('cancel','save'):
            editor_fixed_point(selected,'Отмена' if tag=='cancel' else 'Сохранить')
        shot=folder/(prefix+'.png')
        with Image.open(shot) as im:
            im.load()
            if im.format!='PNG' or im.size!=extent or not has_visible_content(im):
                raise ValueError('missing actual selected native motif editor image: '+tag)
        images[tag]=dict(label=label,png=shot.name,sha256=hashlib.sha256(shot.read_bytes()).hexdigest())
    # Cancel used a different actual selection from Back/Save. PNG equality
    # would indicate a stale screen, regardless of valid-looking XML labels.
    if images['cancel']['sha256']==images['save']['sha256']:
        raise ValueError('native motif editor repeated another selected draft')
    return dict(boundInstance=int(bindings['tasks']),cancelUnchanged=True,backUnchanged=True,
                savedMotif='02',otherInstancesUnchanged=True,editorFinished=True,
                activityBeforeSha256=hashlib.sha256(activity_before.read_bytes()).hexdigest(),
                activityAfterSha256=hashlib.sha256(activity_after.read_bytes()).hexdigest(),
                captures=images)

def boundary_proof(case,row):
    """The native probe must report the projected value, not just draw a PNG."""
    verified={}
    for expected,actual in [('expectedReading','actualReading'),('expectedCache','actualCache'),
                            ('expectedDeviceDate','actualDeviceDate'),('expectedUnit','actualUnit'),('expectedMotif','actualMotif'),
                            ('expectedLessonRows','actualLessonRows'),('expectedRail','actualRail')]:
        if expected in case:
            value=row.get(actual)
            if type(value) is not type(case[expected]) or value!=case[expected]:
                raise ValueError('missing or wrong native '+actual+' for '+case['id'])
            verified[expected]=value
    if 'expectedMinLessonRows' in case or 'expectedMaxLessonRows' in case:
        count=row.get('actualLessonRows')
        minimum=case.get('expectedMinLessonRows',0);maximum=case.get('expectedMaxLessonRows')
        if type(count) is not int or type(minimum) is not int or type(maximum) is not int or not 0<=minimum<=count<=maximum:
            raise ValueError('missing or wrong native actualLessonRows for '+case['id'])
        verified['actualLessonRows']=count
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
           'eyebrow','title','gradeScale','refresh','changes','goal','row-label','row-secondary','row-detail','viewport','metricValue','unit'}|{'motif-'+m for m in MOTIFS if m!='solid'}
    if (type(required) is not bool or required!=(case['family']!='inline')
            or any(type(proof.get(k)) is not bool for k in flags)
            or proof['required']!=required or type(count) is not int or count<0
            or type(roles) is not list or any(type(r) is not str for r in roles)
            or len(set(roles))!=len(roles) or any(r not in legal and not ((r.startswith('row-') and r[4:].isdigit()) or (r.startswith('action-') and r[7:].isdigit())) for r in roles)
            or count<len(roles) or (count==0)!=(len(roles)==0)
            or type(violations) is not list or violations):
        raise ValueError('invalid native placement ledger: '+case['id'])
    motif_roles={r for r in roles if r.startswith('motif-')}
    if len(motif_roles)>1 or ('actualMotif' in row and motif_roles!=(
            set() if row['actualMotif']=='solid' else {'motif-'+row['actualMotif']})):
        raise ValueError('native motif placement contradicts paint: '+case['id'])
    if 'actualRail' in row and row['actualRail']!=('rail' in roles):
        raise ValueError('native rail placement contradicts paint: '+case['id'])
    if case['kind'] in ('now','schedule') and 'actualLessonRows' in row and row['actualLessonRows']!=sum(r.startswith('row-') and r[4:].isdigit() for r in roles):
        raise ValueError('native lesson row ledger contradicts paint: '+case['id'])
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


def motif_image_proof(pixel_hashes,is_apple):
    # Compare native RGBA pixels, not metadata or a manifest's claim. Every
    # advertised choice must produce its own ordinary Home widget appearance;
    # privacy/tint suppression and migration must produce exact same pixels.
    prefix='now-motif-'
    family='medium' if is_apple else '4x2'
    ids=[prefix+m for m in MOTIFS]
    light_ids=[prefix+'light-'+m for m in MOTIFS]
    baseline='now-'+family+'-dark'
    groups=[ids,light_ids]
    for kind in KINDS[1:]:
        for theme in ('light','dark'):
            groups.append([f'{kind}-{family}-{theme}',f'{kind}-motif-{theme}-02',f'{kind}-motif-{theme}-solid'])
    pairs=[(prefix+'01',baseline),(prefix+'light-01','now-'+family+'-light'),
           (prefix+'legacy-solid',prefix+'solid'),
           (prefix+'explicit-override',prefix+'02'),
           (prefix+'invalid-default',prefix+'01'),
           (prefix+'hidden',prefix+'hidden-solid')]
    if is_apple:pairs.append((prefix+'accented',prefix+'accented-solid'))
    for i in [name for group in groups for name in group]+[name for pair in pairs for name in pair]:
        if i not in pixel_hashes:raise ValueError('missing native motif raster '+i)
    for group in groups:
        if len({pixel_hashes[i] for i in group})!=len(group):
            raise ValueError('duplicate native motif pixels: '+group[0])
    for a,b in pairs:
        if pixel_hashes[a]!=pixel_hashes[b]:
            raise ValueError('native motif fallback or privacy mismatch: '+a+' / '+b)
    return dict(distinctChoicesPerTheme=len(ids),otherKindThemeGroups=len(groups)-2,pixelIdenticalControls=len(pairs))


def verify(folder,revision):
    plans={row['id']:row for row in manifest(folder.name)}
    is_apple=folder.name in ('iPad','iPhone')
    if is_apple:require_completed_apple_phase(folder)
    required='SwiftUI-ImageRenderer' if is_apple else 'RemoteViews-applied'
    real=json.loads((folder/'rows.json').read_text())
    ids=[row['id'] for row in real]
    if set(plans)!=set(ids) or len(set(ids))!=len(ids):
        raise ValueError(f'{folder}: missing/duplicate/unexpected native cases {sorted(set(plans)^set(ids))[:6]}')
    evidence=[];fallback=Counter();hash_by={};motif_pixels={}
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
            if 'expectedMotif' in case or case['id'] in (
                    f"{case['kind']}-{'medium' if is_apple else '4x2'}-light",
                    f"{case['kind']}-{'medium' if is_apple else '4x2'}-dark"):
                motif_pixels[case['id']]=hashlib.sha256(image.convert('RGBA').tobytes()).hexdigest()
            evidence.append(dict(id=case['id'],kind=case['kind'],family=case['family'],fixture=case['case'],settings=case['options'],renderMode=case['mode'],textScale=case['textScale'],pixels=image.size,sha256=digest,renderer=required))
            evidence[-1].update(boundary_proof(case,row))
            if not is_apple and 'expectedUnit' in case:
                typography=row.get('nativeTypography');measure=row.get('nativeText')
                if (type(typography) is not dict or type(typography.get('checked')) is not int
                        or typography['checked']<=0 or typography.get('countdown') is not True
                        or type(measure) is not dict or any(measure.get(k,0)!=0 for k in ('ellipsized','incomplete','zeroBounds','clippedPaint'))):
                    raise ValueError('missing or clipped native Android hour typography: '+case['id'])
                evidence[-1]['nativeTypography']=typography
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
    motifs=motif_image_proof(motif_pixels,is_apple)
    golden=json.loads((Path(__file__).resolve().parents[2]/'test/fixtures/widgets/v2/day-rail-geometry.json').read_text())
    if int((folder/'daybar.txt').read_text())!=len(golden['cases']):raise ValueError('native geometry was not checked')
    for name in ('russian-copy.txt','apple-truth.txt' if is_apple else 'android-truth.txt'):
        if not (folder/name).read_text().strip():raise ValueError('missing native content oracle: '+name)
    refresh_assertions=apple_refresh_proof(folder) if is_apple else None
    activity_boundary=apple_activity_boundary_proof(folder) if is_apple else None
    supplemental=[];host_proof=None
    if not is_apple:
        host_proof=bound_host_proof(folder);host_proof['uiBudget']=require_ui_budget(folder,len(evidence))
        host_proof['nativeSync']=android_sync_proof(folder)
        if (folder/'action-resize.txt').read_text().strip()!='18 actual compact action resize checks':raise ValueError('missing compact native action resize proof')
        host_proof['actionResizeCases']=18
        host_proof['timerTypographyCases']=android_timer_typography_proof(folder)
        host_proof['motifEditor']=android_motif_editor_proof(folder)
        host_proof['liveTracking']=android_live_tracking_proof(folder)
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
             notTestedHere=['physical device','SpringBoard or Pixel Launcher','visual system promotion or production notification delivery']+(['live ActivityKit presentation'] if is_apple else []),captures=evidence,supplemental=supplemental,boundHostProof=host_proof,
             reportedTextFallbacks=dict(fallback),nativeMotifProof=motifs)
    if refresh_assertions is not None:out['nativeRefreshAssertions']=refresh_assertions
    if activity_boundary is not None:out['nativeActivityBoundaryProof']=activity_boundary
    (folder/'manifest.json').write_text(json.dumps(out,ensure_ascii=False))
    return len(evidence)

if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__);a.add_argument('--root',type=Path,default=Path('evidence'));a.add_argument('devices',nargs='+',choices=('iPad','iPhone','pixel_6','pixel_tablet'));o=a.parse_args()
    rev=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
    for dev in o.devices:print(dev,verify(o.root/dev,rev),'native cases')
