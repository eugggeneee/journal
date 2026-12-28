"""Install Journal's native, instance-configurable Android widget collection."""
from pathlib import Path
import re, shutil
from .layouts import generated
import xml.etree.ElementTree as ET

ROOT = Path(__file__).parent
CARDS = {'now':'Сейчас','schedule':'Расписание','tasks':'Задания','grades':'Отметки','absences':'Пропуски','week':'Неделя','actions':'Действия'}
DESCRIPTIONS = ['Что идёт сейчас и сколько времени до звонка.','Занятия и замены на выбранный день.','Ближайшие сроки по незавершённым заданиям.','Средний балл и недавние отметки.','Часы пропусков и остаток лимита.','Учебная неделя по дням.','Добавить отметку, пропуск или пометку.']
OLD = 'countdown now bell next day finish tomorrow tasks deadline note grades recent goal limits calendar first remaining overdue duetomorrow add addgrade'.split()
NS='http://schemas.android.com/apk/res/android'
def install(root):
    root=Path(root); res=root/'res'
    generated(res,CARDS)
    java=root/'java/eugggeneee/journal'; java.mkdir(exist_ok=True,parents=True)
    for f in (ROOT/'native').glob('*.java'): shutil.copyfile(f,java/f.name)
    shutil.copytree(ROOT/'res',res,dirs_exist_ok=True)
    pkg='eugggeneee.journal'
    for folder in ('xml','values','layout','drawable','values-v31'):
        (res/folder).mkdir(exist_ok=True,parents=True)
    values=ET.Element('resources')
    receivers=[]
    for (key,title),desc in zip(CARDS.items(),DESCRIPTIONS):
        cls='JournalV2'+key.capitalize()
        (java/(cls+'.java')).write_text(f'package {pkg};\npublic final class {cls} extends JournalWidgetV2Provider {{}}\n')
        receivers.append(f'<receiver android:name=".{cls}" android:label="@string/v2_{key}" android:exported="false"><intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter><meta-data android:name="android.appwidget.provider" android:resource="@xml/v2_{key}"/></receiver>')
        ET.SubElement(values,'string',name='v2_'+key).text=title
        ET.SubElement(values,'string',name='v2_'+key+'_desc').text=desc
        (res/f'xml/v2_{key}.xml').write_text(f'''<appwidget-provider xmlns:android="{NS}" android:minWidth="250dp" android:minHeight="110dp" android:minResizeWidth="108dp" android:minResizeHeight="44dp" android:targetCellWidth="4" android:targetCellHeight="2" android:resizeMode="horizontal|vertical" android:widgetCategory="home_screen|keyguard" android:widgetFeatures="reconfigurable|configuration_optional" android:description="@string/v2_{key}_desc" android:updatePeriodMillis="1800000" android:initialLayout="@layout/v2_widget_loading" android:initialKeyguardLayout="@layout/v2_widget_loading" android:configure="{pkg}.JournalWidgetConfigureV2" android:previewLayout="@layout/v2_preview_{key}" android:previewImage="@drawable/v2_gallery_{key}"/>''')
    for folder,default in [('values','28dp'),('values-v31','@android:dimen/system_app_widget_background_radius')]:
        (res/folder/'v2_widget_dims.xml').write_text('<resources><dimen name="v2_widget_radius">'+default+'</dimen></resources>')
    ET.ElementTree(values).write(res/'values/v2_widget_names.xml',encoding='utf-8',xml_declaration=True)
    # This JSON contained only decorative paths for retired widgets, never user data.
    (root/'assets/journal-art.json').unlink(missing_ok=True)
    # Delete precisely the retired generator's private resources only; never remove
    # the whole res/xml directory (it also contains backup / file-sharing providers).
    for name in OLD:
        (res/f'xml/journal_{name}.xml').unlink(missing_ok=True)
    for name in ('layout/journal_widget.xml','values/journal_widget_catalog.xml','drawable/journal_refresh_tone.xml'):
        (res/name).unlink(missing_ok=True)
    manifest=root/'AndroidManifest.xml'; xml=manifest.read_text()
    for marker in ('JournalWidgets', 'JournalWidgetsV2'):
        xml=re.sub(r'\s*<!-- '+marker+r' -->.*?<!-- /'+marker+r' -->','',xml,flags=re.S)
    attrs='android:exported="true" android:theme="@style/JournalWidgetConfigThemeV2" android:excludeFromRecents="true"'
    receivers += [f'<activity android:name=".JournalWidgetConfigureV2" {attrs}><intent-filter><action android:name="android.appwidget.action.APPWIDGET_CONFIGURE"/></intent-filter></activity>',
                  '<receiver android:name=".JournalWidgetEventsV2" android:exported="false"><intent-filter><action android:name="android.intent.action.MY_PACKAGE_REPLACED"/><action android:name="android.intent.action.BOOT_COMPLETED"/><action android:name="android.intent.action.DATE_CHANGED"/><action android:name="android.intent.action.TIME_SET"/><action android:name="android.intent.action.TIMEZONE_CHANGED"/></intent-filter></receiver>',
                  '<receiver android:name=".JournalWidgetRefreshReceiverV2" android:exported="false"/>']
    block='\n        <!-- JournalWidgetsV2 -->\n        '+'\n        '.join(receivers)+'\n        <!-- /JournalWidgetsV2 -->\n'
    if 'android.permission.POST_PROMOTED_NOTIFICATIONS' not in xml:
        xml=xml.replace('<application','<uses-permission android:name="android.permission.POST_PROMOTED_NOTIFICATIONS"/>\n    <application',1)
    if 'android.permission.RECEIVE_BOOT_COMPLETED' not in xml:
        xml=xml.replace('<application','<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application',1)
    xml=xml.replace('android:name="${applicationName}"','android:name=".JournalApplication"')
    manifest.write_text(re.sub(r'\s*</application>',lambda _:block+'</application>',xml,count=1))

def install_project(project):
    """Call after flutter create + launcher icon generation. Safe on a v1 checkout or repeated builds."""
    project=Path(project); root=project/'android/app/src/main'
    activity=next((root/'kotlin').rglob('MainActivity.kt'))
    code=activity.read_text(); hook='super.configureFlutterEngine(flutterEngine)'
    if hook not in code:raise RuntimeError('Не найдена регистрация Flutter Android')
    if 'Widgets.bind(this, flutterEngine)' not in code:code=code.replace(hook,hook+'\n        Widgets.bind(this, flutterEngine)',1)
    if 'override fun onNewIntent(' not in code:
        marker='    override fun configureFlutterEngine('
        if marker not in code:raise RuntimeError('Не найден обработчик intent')
        code=code.replace(marker,'    override fun onNewIntent(intent: android.content.Intent) {\n        setIntent(intent)\n        super.onNewIntent(intent)\n    }\n\n'+marker,1)
    if 'Widgets.notifyRoute(flutterEngine, intent)' not in code:
        marker='        super.onNewIntent(intent)'
        if marker not in code:raise RuntimeError('Не найден обработчик нового перехода')
        code=code.replace(marker,marker+'\n        Widgets.notifyRoute(flutterEngine, intent)',1)
    activity.write_text(code)
    install(root)
    for name in ('Widgets.kt','WidgetRefreshV2.kt','JournalWidgetMotif.kt'):shutil.copyfile(ROOT/name,activity.parent/name)
    # StudyClock is shared by the app's scheduling background service.
    shutil.copyfile(ROOT.parent/'StudyClock.kt',activity.parent/'StudyClock.kt')
    (activity.parent/'WidgetRefresh.kt').unlink(missing_ok=True)
    (root/'res/font').mkdir(exist_ok=True)
    # Native Android system typography for every non-countdown label.
    # Preserve the exact app brand digits (never another version of the font).
    shutil.copyfile(project/'assets/fonts/JournalTimerDigits-Regular.ttf',root/'res/font/journal_timer.ttf')
    (root/'res/font/journal_roboto_flex.ttf').unlink(missing_ok=True)
    app=root.parent.parent
    build=next(x for x in (app/'build.gradle.kts',app/'build.gradle') if x.is_file())
    clause='implementation("androidx.work:work-runtime:2.11.2")'
    if clause not in build.read_text():build.write_text(build.read_text().rstrip()+'\n\ndependencies {\n    '+clause+'\n}\n')
    # Dynamic lookup is necessary on API<31 for palette-specific drawables with rounded corners.
    (root/'res/raw').mkdir(exist_ok=True)
    (root/'res/raw/v2_keep.xml').write_text('<resources xmlns:tools="http://schemas.android.com/tools" tools:keep="@drawable/v2_*,@layout/v2_*,@font/journal_*"/>')
