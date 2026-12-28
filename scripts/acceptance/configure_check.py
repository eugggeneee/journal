"""Refuse a screenshot of a stale or unrelated screen. Input is an AVD UIAutomator dump."""
from pathlib import Path
import sys, re, json
import xml.etree.ElementTree as ET
LABELS={'now':'Сейчас','schedule':'Расписание','tasks':'Задания','grades':'Отметки',
        'absences':'Пропуски','week':'Неделя','actions':'Действия'}

def require_editor(path,kind):
    rows=[n for n in ET.parse(path).iter('node') if n.get('package')=='eugggeneee.journal']
    labels={n.get('text','') for n in rows}
    descriptions={n.get('content-desc','') for n in rows}
    if not {'Виджеты Journal',LABELS[kind]} <= labels or 'Предпросмотр виджета' not in descriptions:
        raise ValueError('not the bound production '+kind+' editor')

def bounds(node):
    match=re.fullmatch(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]',node.get('bounds',''))
    if not match: raise ValueError('missing native bounds')
    a,b,c,d=map(int,match.groups())
    if c<=a or d<=b: raise ValueError('zero-size native editor control')
    return a,b,c,d

def require_polished_editor(path,kind):
    # Inspect the real bound production Activity, not a Flutter substitute.
    require_editor(path,kind)
    rows=[n for n in ET.parse(path).iter('node') if n.get('package')=='eugggeneee.journal']
    def button(label):
        candidates=[n for n in rows if n.get('text')==label and n.get('clickable')=='true' and n.get('enabled')=='true']
        if len(candidates)!=1: raise ValueError('missing visible actionable '+label)
        return bounds(candidates[0])
    cancel=button('Отмена');save=button('Сохранить')
    if cancel[3]>save[1]: raise ValueError('fixed editor actions overlap')
    preview=[n for n in rows if n.get('content-desc')=='Предпросмотр виджета']
    if not preview: raise ValueError('missing native live preview')
    p=bounds(preview[0])
    if p[1]<cancel[1] or p[3]>save[1]: raise ValueError('preview extends behind fixed controls')
    return cancel,save

def editor_point(path,kind,target):
    cancel,save=require_polished_editor(path,kind)
    if target=='cancel':box=cancel
    elif target=='save':box=save
    else:
        matches=[n for n in ET.parse(path).iter('node') if n.get('package')=='eugggeneee.journal'
                 and n.get('content-desc')==target and n.get('clickable')=='true' and n.get('enabled')=='true']
        if len(matches)!=1:raise ValueError('missing actionable editor option '+target)
        box=bounds(matches[0])
    return ((box[0]+box[2])//2,(box[1]+box[3])//2)

def _native_root(path):
    return ET.parse(path).getroot()

def _is_native(node):
    return node.tag=='node' and node.get('package')=='eugggeneee.journal'

def _unique(nodes,label):
    if len(nodes)!=1:raise ValueError('missing or ambiguous native '+label)
    return nodes[0]

def _center(node):
    a,b,c,d=bounds(node)
    return (a+c)//2,(b+d)//2

def _motif_spinner(root):
    # Stable production accessibility description + native control class.
    return _unique([n for n in root.iter('node') if _is_native(n)
                    and n.get('class')=='android.widget.Spinner'
                    and n.get('content-desc')=='Узор фона'
                    and n.get('enabled')=='true' and n.get('clickable')=='true'],'motif Spinner')

def motif_control_point(path):
    return _center(_motif_spinner(_native_root(path)))

def require_selected_motif(path,label):
    root=_native_root(path);spinner=_motif_spinner(root)
    box=bounds(spinner)
    # Native UIAutomator normally exposes the selected TextView as Spinner's
    # child. Some Android releases flatten that child; accept exact visible
    # label within the Spinner bounds, never a free-floating dropdown label.
    options=[n for n in spinner.iter('node') if n.get('text')==label]
    if not options:
        for n in root.iter('node'):
            if not _is_native(n) or n.get('text')!=label:continue
            a,b,c,d=bounds(n)
            if box[0]<=a<c<=box[2] and box[1]<=b<d<=box[3]:options.append(n)
    if len(options)!=1:raise ValueError('actual native motif selection is not '+label)
    bounds(options[0])
    return _center(spinner)

def motif_choice_point(path,label):
    root=_native_root(path)
    # Spinner's MODE_DROPDOWN renders choices inside a native ListView,
    # whose TextView rows can be clickable via their AdapterView parent.
    lists=[n for n in root.iter('node') if _is_native(n)
           and n.get('class','').endswith('ListView')]
    choices=[n for group in lists for n in group.iter('node') if _is_native(n)
             and n.get('text')==label and n.get('enabled')=='true']
    return _center(_unique(choices,'dropdown motif option '+label))

def editor_fixed_point(path,label):
    if label not in ('Отмена','Сохранить'):raise ValueError('unexpected fixed editor action')
    root=_native_root(path)
    if not any(_is_native(n) and n.get('text')=='Виджеты Journal' for n in root.iter('node')):
        raise ValueError('missing native editor header')
    return _center(_unique([n for n in root.iter('node') if _is_native(n)
                           and n.get('text')==label and n.get('clickable')=='true'
                           and n.get('enabled')=='true'],label))

def scroll_swipe(path,popup=False):
    root=_native_root(path)
    klass='ListView' if popup else 'ScrollView'
    n=_unique([n for n in root.iter('node') if _is_native(n)
               and n.get('class','').endswith(klass) and n.get('scrollable')=='true'],klass)
    a,b,c,d=bounds(n);h=d-b
    if h<60:raise ValueError('native scroll container too small')
    return ((a+c)//2,b+int(h*.82),(a+c)//2,b+int(h*.24))

def require_editor_activity(path,opened):
    """The OS task history and positive resumed Activity must agree.

    A popup changing focus, missing/empty adb output, or an editor still in
    the task's history cannot masquerade as an acknowledged successful Save.
    """
    text=path.read_text(encoding='utf-8')
    component=r'([A-Za-z0-9_$.]+/[A-Za-z0-9_$.]+)'
    editor='eugggeneee.journal.JournalWidgetConfigureV2'
    def qualified(value):
        package,klass=value.split('/',1)
        return package+klass if klass.startswith('.') else klass
    resumed=[qualified(v) for v in re.findall(
        r'(?m)^\s*(?:topResumedActivity|mResumedActivity)\s*[=:]\s*ActivityRecord\{[^\n]*?\s'+component+r'(?:\s|\})',text)]
    history=[qualified(v) for v in re.findall(
        r'(?m)^\s*\*\s*Hist\s+#\d+:\s*ActivityRecord\{[^\n]*?\s'+component+r'(?:\s|\})',text)]
    if not resumed or not history:
        raise ValueError('missing real Android resumed Activity or task history')
    if opened:
        if editor not in resumed or editor not in history:
            raise ValueError('expected bound widget editor Activity is not open')
    elif editor in resumed or editor in history:
        raise ValueError('widget editor has not completed its Save / host acknowledgment')
    return dict(resumed=resumed,editorOpen=opened)

def instance_options(path):
    return {n.get('name'):json.loads(n.text or '{}') for n in ET.parse(path).getroot()
            if n.tag=='string' and (n.get('name') or '').startswith('instance:')}

def require_instance_changes(before,after,selected=None,motif=None):
    original=instance_options(before);updated=instance_options(after)
    if selected is None:
        if original!=updated:raise ValueError('cancel changed a saved widget instance')
    else:
        key='instance:'+selected
        if key not in updated or updated[key].get('color')!='light':raise ValueError('explicit save did not persist selected palette')
        if motif is not None:
            if (motif not in tuple(f'{n:02d}' for n in range(1,11))+('solid',)
                    or updated[key].get('motif')!=motif
                    or updated[key].get('illustration') is not (motif!='solid')
                    or original.get(key,{}).get('motif','01')==motif):
                raise ValueError('explicit save did not persist distinct selected motif')

        if {k:v for k,v in original.items() if k!=key}!={k:v for k,v in updated.items() if k!=key}:
            raise ValueError('save mutated another widget instance')

BASELINE_PROVIDERS={'eugggeneee.journal.JournalCountdown','eugggeneee.journal.JournalDay'}

def require_baseline_receipt(path):
    rows=json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(rows,list) or len(rows)!=2:
        raise ValueError('two predecessor pins required')
    ids=set();names=set()
    for row in rows:
        if not isinstance(row,dict) or set(row)!={'id','provider'}:
            raise ValueError('invalid predecessor pin')
        widget_id=row['id'];provider=row['provider']
        if type(widget_id) is not int or widget_id<=0 or not isinstance(provider,str):
            raise ValueError('invalid predecessor identity')
        ids.add(widget_id);names.add(provider)
    if len(ids)!=2 or names!=BASELINE_PROVIDERS:
        raise ValueError('wrong predecessor pin set')
    return rows

if __name__=='__main__':
    try:
        if sys.argv[1]=='baseline':
            require_baseline_receipt(Path(sys.argv[2]))
        elif sys.argv[1]=='instances':
            require_instance_changes(Path(sys.argv[2]),Path(sys.argv[3]),sys.argv[4] if len(sys.argv)>4 else None,
                                     sys.argv[5] if len(sys.argv)>5 else None)
        elif sys.argv[1]=='editor-activity':
            if sys.argv[3] not in ('opened','closed'):raise ValueError('unknown editor Activity state')
            require_editor_activity(Path(sys.argv[2]),sys.argv[3]=='opened')
        elif sys.argv[1]=='motif-control':
            print(*motif_control_point(Path(sys.argv[2])))
        elif sys.argv[1]=='motif-choice':
            print(*motif_choice_point(Path(sys.argv[2]),sys.argv[3]))
        elif sys.argv[1]=='motif-selected':
            print(*require_selected_motif(Path(sys.argv[2]),sys.argv[3]))
        elif sys.argv[1]=='editor-fixed':
            print(*editor_fixed_point(Path(sys.argv[2]),sys.argv[3]))
        elif sys.argv[1]=='editor-scroll':
            print(*scroll_swipe(Path(sys.argv[2]),len(sys.argv)>3 and sys.argv[3]=='popup'))
        elif len(sys.argv)==4:
            print(*editor_point(Path(sys.argv[1]),sys.argv[2],sys.argv[3]))
        else:
            require_polished_editor(Path(sys.argv[1]),sys.argv[2])
    except (ValueError,ET.ParseError,FileNotFoundError) as e:
        print(e,file=sys.stderr);sys.exit(1)
