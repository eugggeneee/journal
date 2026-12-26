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

def instance_options(path):
    return {n.get('name'):json.loads(n.text or '{}') for n in ET.parse(path).getroot()
            if n.tag=='string' and (n.get('name') or '').startswith('instance:')}

def require_instance_changes(before,after,selected=None):
    original=instance_options(before);updated=instance_options(after)
    if selected is None:
        if original!=updated:raise ValueError('cancel changed a saved widget instance')
    else:
        key='instance:'+selected
        if key not in updated or updated[key].get('color')!='light':raise ValueError('explicit save did not persist selected palette')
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
            require_instance_changes(Path(sys.argv[2]),Path(sys.argv[3]),sys.argv[4] if len(sys.argv)>4 else None)
        elif len(sys.argv)==4:
            print(*editor_point(Path(sys.argv[1]),sys.argv[2],sys.argv[3]))
        else:
            require_polished_editor(Path(sys.argv[1]),sys.argv[2])
    except (ValueError,ET.ParseError,FileNotFoundError) as e:
        print(e,file=sys.stderr);sys.exit(1)
