"""Install native Journal RemoteViews and their provider metadata in a generated Android app."""
from pathlib import Path
import re
from xml.sax.saxutils import escape

KINDS = (
    ('Timer', 'Таймер пары', 'Время до начала или конца пары', 2, 2),
    ('Next', 'Следующая пара', 'Предмет, время и аудитория следующей пары', 2, 2),
    ('Progress', 'Ход дня', 'Дорожка пар и перерывов с ходом учебного дня', 4, 2),
    ('Agenda', 'Расписание на день', 'Пары сегодня в порядке начала', 4, 3),
    ('Week', 'Учебная неделя', 'Количество пар по дням учебной недели', 4, 3),
    ('Summary', 'Сводка', 'Задания, средний балл и пропуски', 4, 2),
    ('Tasks', 'Задания', 'Невыполненные задания', 4, 3),
    ('Deadline', 'Ближайший дедлайн', 'Срок ближайшего невыполненного задания', 2, 2),
    ('Average', 'Средний балл', 'Среднее по отметкам в Journal', 2, 2),
    ('Allowance', 'Запас пропусков', 'Сколько часов осталось в пределах выбранного лимита', 2, 2),
    ('QuickAdd', 'Быстро добавить', 'Действия: отметка, пропуск или пометка', 4, 2),
    ('Teacher', 'Преподаватель', 'Преподаватель текущей или следующей пары', 2, 2),
    ('Changes', 'Изменения расписания', 'Число изменений в расписании', 2, 2),
    ('LockTimer', 'Таймер · Без личных данных', 'Время до конца или начала, без предмета', 3, 2),
    ('LockNext', 'Следующая · Без личных данных', 'Только время следующей пары', 3, 2),
    ('LockProgress', 'Ход дня · Без личных данных', 'Только число прошедших пар', 3, 2),
    ('LockAgenda', 'Пары · Без личных данных', 'Только количество пар и дата', 3, 2),
    ('LockOpen', 'Открыть Journal', 'Переход в Journal без личных данных', 3, 2),
)
NS = 'http://schemas.android.com/apk/res/android'
HERE = Path(__file__).parent
START = '<!-- journal-widgets:start -->'
END = '<!-- journal-widgets:end -->'

LAYOUT = f'''<?xml version="1.0" encoding="utf-8"?>
<FrameLayout xmlns:android="{NS}"
    android:id="@+id/jw_root" android:layout_width="match_parent"
    android:layout_height="match_parent" android:background="@drawable/jw_surface"
    android:clipToOutline="true">
    <ImageView android:id="@+id/jw_art" android:layout_width="match_parent"
        android:layout_height="match_parent" android:scaleType="fitXY"
        android:importantForAccessibility="no" android:contentDescription="@null" />
    <LinearLayout android:id="@+id/jw_body" android:layout_width="match_parent"
        android:layout_height="match_parent" android:orientation="vertical"
        android:paddingStart="12dp" android:paddingEnd="12dp"
        android:paddingTop="9dp" android:paddingBottom="9dp"
        android:gravity="center_vertical">
        <TextView android:id="@+id/jw_title" android:layout_width="match_parent"
            android:layout_height="wrap_content" android:maxLines="1" android:ellipsize="end"
            android:includeFontPadding="false" android:fontFamily="sans-serif-medium"
            android:text="Journal" android:textColor="#E3E1E9" android:textSize="11sp" />
        <TextView android:id="@+id/jw_value" android:layout_width="match_parent"
            android:layout_height="wrap_content" android:maxLines="1" android:ellipsize="end"
            android:includeFontPadding="false" android:fontFamily="sans-serif-black"
            android:textColor="#E3E1E9" android:textSize="27sp" />
        <Chronometer android:id="@+id/jw_timer" android:layout_width="match_parent"
            android:layout_height="wrap_content" android:maxLines="1" android:ellipsize="end"
            android:includeFontPadding="false" android:fontFamily="@font/jw_timer_digits"
            android:textColor="#E3E1E9" android:textSize="27sp" android:visibility="gone" />
        <TextView android:id="@+id/jw_hint" android:layout_width="match_parent"
            android:layout_height="wrap_content" android:maxLines="1" android:ellipsize="end"
            android:includeFontPadding="false"
            android:textColor="#E3E1E9" android:textSize="11sp" />
        {{rows}}
        <LinearLayout android:id="@+id/jw_actions" android:layout_width="match_parent"
            android:layout_height="wrap_content" android:orientation="horizontal"
            android:layout_marginTop="4dp" android:visibility="gone">
            {{actions}}
        </LinearLayout>
    </LinearLayout>
</FrameLayout>
'''

def write(path: Path, text: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8')


def install(android: Path, package: str) -> None:
    if package != 'eugggeneee.journal':
        raise ValueError(f'Unexpected Journal Android package: {package}')
    res = android / 'res'
    font = res / 'font/jw_timer_digits.ttf'
    font.parent.mkdir(parents=True, exist_ok=True)
    font.write_bytes((HERE.parents[2] / 'assets/fonts/JournalTimerDigits-Regular.ttf').read_bytes())
    for source in sorted(HERE.glob('*.java')):
        write(android / 'java' / Path(*package.split('.')) / 'widgets' / source.name,
              source.read_text(encoding='utf-8'))
    rows = '\n'.join(f'''<TextView android:id="@+id/jw_row{i}" android:layout_width="match_parent"
         android:layout_height="wrap_content" android:layout_marginTop="3dp" android:maxLines="1"
         android:ellipsize="end" android:includeFontPadding="false" android:textSize="12sp"
         android:textColor="#E3E1E9" android:visibility="gone" />''' for i in range(1, 5))
    actions = '\n'.join(f'''<TextView android:id="@+id/jw_action{i}" android:layout_width="0dp"
         android:layout_height="48dp" android:layout_weight="1" android:layout_marginEnd="3dp"
         android:maxLines="1" android:ellipsize="end" android:gravity="center"
         android:fontFamily="sans-serif-medium" android:textSize="11sp"
         android:background="@drawable/jw_button" />''' for i in range(1, 4))
    write(res / 'layout/jw_card.xml', LAYOUT.format(rows=rows, actions=actions))
    write(res / 'drawable/jw_surface.xml', f'''<shape xmlns:android="{NS}">
         <corners android:radius="24dp" /><solid android:color="#1F1F25" /></shape>
''')
    write(res / 'drawable/jw_button.xml', f'''<shape xmlns:android="{NS}">
         <corners android:radius="20dp" /><solid android:color="#1F1F25" /></shape>
''')
    resources, receivers = [], []
    for kind, title, description, columns, rows in KINDS:
        key = 'jw_' + re.sub(r'(?<!^)([A-Z])', r'_\1', kind).lower()
        resources.extend([
            f'<string name="{key}_title">{escape(title)}</string>',
            f'<string name="{key}_description">{escape(description)}</string>',
        ])
        receivers.append(f'''        <receiver android:name=".widgets.JournalWidgets${kind}"
            android:label="@string/{key}_title" android:exported="false">
            <intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE" /></intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/{key}" />
        </receiver>''')
        lock = kind.startswith('Lock')
        # Use the symbolic opt-out so AAPT also verifies this privacy declaration.
        category = 'home_screen|keyguard' if lock else 'home_screen|not_keyguard'
        category_legacy = 'home_screen|keyguard' if lock else 'home_screen'
        base = f'''<appwidget-provider xmlns:android="{NS}"
            android:initialLayout="@layout/jw_card"
            android:minWidth="{86 if columns == 2 else 156}dp" android:minHeight="84dp"
            android:minResizeWidth="{52 if not lock else 94}dp"
            android:minResizeHeight="{52 if not lock else 68}dp"
            android:resizeMode="horizontal|vertical" android:updatePeriodMillis="0"'''
        write(res / f'xml/{key}.xml', base +
              f' android:widgetCategory="{category_legacy}" />\n')
        write(res / f'xml-v31/{key}.xml', base +
              f''' android:widgetCategory="{category}"
              android:targetCellWidth="{columns}" android:targetCellHeight="{rows}"
              android:description="@string/{key}_description" />\n''')
    write(res / 'values/jw_labels.xml', '<resources>\n' + '\n'.join(resources) + '\n</resources>\n')
    manifest = android / 'AndroidManifest.xml'
    original = manifest.read_text(encoding='utf-8')
    content = re.sub(r'\s*' + re.escape(START) + r'.*?' + re.escape(END) + r'\s*(?=</application>)', '', original, flags=re.S)
    clock = '''        <receiver android:name=".widgets.JournalWidgets$Clock" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.TIME_SET" />
                <action android:name="android.intent.action.TIMEZONE_CHANGED" />
                <action android:name="android.intent.action.LOCALE_CHANGED" />
            </intent-filter>
        </receiver>
'''
    permissions = '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />'
    if 'android.permission.RECEIVE_BOOT_COMPLETED' not in content:
        content = re.sub(r'(?=<application\b)', permissions + '\n    ', content, count=1)
    if content.count('</application>') != 1:
        raise ValueError('Expected one generated Android application')
    block = '\n        ' + START + '\n' + '\n'.join(receivers) + '\n' + clock + '        ' + END + '\n    '
    manifest.write_text(content.replace('</application>', block + '</application>'), encoding='utf-8')
