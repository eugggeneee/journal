"""Refuse a screenshot of a stale or unrelated screen. Input is an AVD UIAutomator dump."""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET
LABELS={'now':'Сейчас','schedule':'Расписание','tasks':'Задания','grades':'Отметки',
        'absences':'Пропуски','week':'Неделя','actions':'Действия'}

def require_editor(path,kind):
    rows=[n for n in ET.parse(path).iter('node') if n.get('package')=='eugggeneee.journal']
    labels={n.get('text','') for n in rows}
    descriptions={n.get('content-desc','') for n in rows}
    if not {'Виджеты Journal',LABELS[kind]} <= labels or 'Предпросмотр виджета' not in descriptions:
        raise ValueError('not the bound production '+kind+' editor')

if __name__=='__main__':
    try: require_editor(Path(sys.argv[1]),sys.argv[2])
    except (ValueError,ET.ParseError,FileNotFoundError) as e:
        print(e,file=sys.stderr);sys.exit(1)
