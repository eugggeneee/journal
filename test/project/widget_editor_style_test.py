"""Contract checks for the native editor; actual UI is checked through the AVD Activity gate."""
from pathlib import Path
import tempfile
import unittest
import sys
ROOT=Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/acceptance'))
from configure_check import (require_polished_editor,editor_point,require_instance_changes,
    motif_control_point,motif_choice_point,require_selected_motif,editor_fixed_point,scroll_swipe,require_editor_activity)

class NativeEditorStyle(unittest.TestCase):
    def setUp(self):
        self.editor=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetConfigureV2.java').read_text()
    def proof(self, cancel='true', save_bounds='[16,820][344,876]', preview='[16,200][344,380]'):
        p='eugggeneee.journal'
        return f'''<hierarchy>
        <node package="{p}" text="Виджеты Journal" bounds="[16,36][200,75]"/>
        <node package="{p}" text="Расписание" bounds="[16,96][344,150]"/>
        <node package="{p}" text="Отмена" clickable="{cancel}" enabled="true" bounds="[244,36][344,84]"/>
        <node package="{p}" text="Сохранить" clickable="true" enabled="true" bounds="{save_bounds}"/>
        <node package="{p}" content-desc="Предпросмотр виджета" bounds="{preview}"/>
        <node package="{p}" content-desc="Светлая" clickable="true" enabled="true" bounds="[80,400][128,448]"/>
        </hierarchy>'''
    def test_exact_native_editor_controls(self):
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'ui.xml';f.write_text(self.proof())
            self.assertEqual(require_polished_editor(f,'schedule'),((244,36,344,84),(16,820,344,876)))
            self.assertEqual(editor_point(f,'schedule','Светлая'),(104,424))
            self.assertEqual(editor_point(f,'schedule','cancel'),(294,60))
            for xml in (self.proof(cancel='false'),self.proof(save_bounds='[16,70][344,100]'),self.proof(preview='[16,200][344,900]')):
                f.write_text(xml)
                with self.assertRaises(ValueError):require_polished_editor(f,'schedule')
    def test_cancel_and_save_instance_contract(self):
        with tempfile.TemporaryDirectory() as d:
            before=Path(d)/'before.xml';after=Path(d)/'after.xml'
            before.write_text('<map><string name="instance:7">{"color":"dark"}</string></map>')
            after.write_text(before.read_text());require_instance_changes(before,after)
            after.write_text('<map><string name="instance:7">{"color":"dark"}</string><string name="instance:8">{"color":"light"}</string></map>')
            require_instance_changes(before,after,'8')
            with self.assertRaises(ValueError):require_instance_changes(before,after)
            after.write_text('<map><string name="instance:7">{"color":"rose"}</string><string name="instance:8">{"color":"light"}</string></map>')
            with self.assertRaises(ValueError):require_instance_changes(before,after,'8')
    def test_real_native_spinner_selectors_use_observed_accessibility_bounds(self):
        p='eugggeneee.journal'
        selected=f"""<hierarchy>
        <node package="{p}" text="Виджеты Journal" bounds="[16,36][200,75]"/>
        <node package="{p}" text="Отмена" clickable="true" enabled="true" bounds="[244,36][344,84]"/>
        <node package="{p}" text="Сохранить" clickable="true" enabled="true" bounds="[16,820][344,876]"/>
        <node package="{p}" class="android.widget.ScrollView" scrollable="true" bounds="[10,90][350,812]">
          <node package="{p}" class="android.widget.Spinner" content-desc="Узор фона" clickable="true" enabled="true" bounds="[16,610][344,666]">
            <node package="{p}" class="android.widget.TextView" text="02 · Орбита" enabled="true" bounds="[18,612][342,664]"/>
          </node>
        </node></hierarchy>"""
        popup=f"""<hierarchy><node package="{p}" class="android.widget.ListView" scrollable="true" bounds="[16,180][344,760]">
            <node package="{p}" class="android.widget.TextView" text="Сплошной фон" enabled="true" bounds="[16,680][344,736]"/>
        </node></hierarchy>"""
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'ui.xml';f.write_text(selected)
            self.assertEqual(motif_control_point(f),(180,638))
            self.assertEqual(require_selected_motif(f,'02 · Орбита'),(180,638))
            self.assertEqual(editor_fixed_point(f,'Сохранить'),(180,848))
            self.assertEqual(scroll_swipe(f),(180,682,180,263))
            with self.assertRaises(ValueError):require_selected_motif(f,'01 · Классический')
            f.write_text(selected.replace('content-desc="Узор фона" clickable="true" enabled="true"','content-desc="Узор фона" clickable="true" enabled="false"'))
            with self.assertRaises(ValueError):motif_control_point(f)
            f.write_text(popup);self.assertEqual(motif_choice_point(f,'Сплошной фон'),(180,708))
            self.assertEqual(scroll_swipe(f,True),(180,655,180,319))
            with self.assertRaises(ValueError):motif_choice_point(f,'02 · Орбита')
            f.write_text(popup.replace('android.widget.ListView','android.widget.FrameLayout'))
            with self.assertRaises(ValueError):motif_choice_point(f,'Сплошной фон')
            f.write_text(popup.replace('enabled="true"','enabled="false"'))
            with self.assertRaises(ValueError):motif_choice_point(f,'Сплошной фон')
    def test_save_ack_requires_positive_resumed_activity_and_no_live_configuration(self):
        opened="""Display #0 (activities from top to bottom):
          * Task{a #23}
            topResumedActivity=ActivityRecord{abc u0 eugggeneee.journal/.JournalWidgetConfigureV2 t23}
            * Hist  #1: ActivityRecord{abc u0 eugggeneee.journal/.JournalWidgetConfigureV2 t23}
            * Hist  #0: ActivityRecord{def u0 eugggeneee.journal/.Probe t23}
        """
        closed="""Display #0 (activities from top to bottom):
          * Task{a #23}
            topResumedActivity=ActivityRecord{def u0 eugggeneee.journal/.Probe t23}
            * Hist  #0: ActivityRecord{def u0 eugggeneee.journal/.Probe t23}
        """
        with tempfile.TemporaryDirectory() as d:
            f=Path(d)/'state.txt';f.write_text(opened)
            self.assertTrue(require_editor_activity(f,True)['editorOpen'])
            with self.assertRaises(ValueError):require_editor_activity(f,False)
            f.write_text(closed)
            self.assertFalse(require_editor_activity(f,False)['editorOpen'])
            with self.assertRaises(ValueError):require_editor_activity(f,True)
            f.write_text(closed.replace('topResumedActivity=','mResumedActivity: '))
            self.assertFalse(require_editor_activity(f,False)['editorOpen'])
            # Losing focus to another Activity still isn't a successful Save
            # while the original editor is alive in the task history.
            f.write_text(opened.replace('topResumedActivity=ActivityRecord{abc u0 eugggeneee.journal/.JournalWidgetConfigureV2','topResumedActivity=ActivityRecord{def u0 eugggeneee.journal/.Probe'))
            with self.assertRaises(ValueError):require_editor_activity(f,False)
            for stale in ('','topResumedActivity=null','* Hist  #0: ActivityRecord{def u0 eugggeneee.journal/.Probe t23}','topResumedActivity=ActivityRecord{def u0 eugggeneee.journal/.Probe t23}'):
                f.write_text(stale)
                with self.assertRaises(ValueError):require_editor_activity(f,False)
    def test_motif_save_distinct_and_other_instances_unchanged(self):
        with tempfile.TemporaryDirectory() as d:
            before=Path(d)/'before.xml';after=Path(d)/'after.xml'
            before.write_text('<map><string name="instance:7">{"color":"dark","motif":"10"}</string></map>')
            unchanged='<string name="instance:7">{"color":"dark","motif":"10"}</string>'
            for motif,art,valid in [('02','true',True),('02','false',False),('01','true',False),('02','null',False),('solid','false',False)]:
                after.write_text('<map>'+unchanged+'<string name="instance:8">{"color":"light","motif":"'+motif+'","illustration":'+art+'}</string></map>')
                if valid:require_instance_changes(before,after,'8','02')
                else:
                    with self.assertRaises(ValueError):require_instance_changes(before,after,'8','02')
            after.write_text('<map>'+unchanged.replace('"10"','"03"')+'<string name="instance:8">{"color":"light","motif":"02","illustration":true}</string></map>')
            with self.assertRaises(ValueError):require_instance_changes(before,after,'8','02')
    def test_journal_style_roles_and_native_controls(self):
        s=self.editor
        for role in ('0xfffbf8ff','0xfff5f2fa','0xff4f5b92','0xff121318','0xff1b1b21','0xffb8c3ff'):
            self.assertIn(role,s)
        self.assertIn('OUTER=28, INNER=8, INSET=16, SEAM=2',s)
        self.assertIn('JournalWidgetRenderV2.face(this)',s)
        self.assertIn('Math.min(dp(MAX_WIDTH),MeasureSpec.getSize(ws)',s)
        self.assertIn('paletteColumnsFor(px,dp(48))',s)
        self.assertIn('new Switch(this)',s)
        self.assertIn('new Spinner(this,Spinner.MODE_DROPDOWN)',s)
        self.assertIn('new DatePickerDialog(this',s)
        self.assertIn('JournalWidgetRenderV2.preview(this,id,kind,sz[0],sz[1],lock,now,opts)',s)
        self.assertIn('content.setScaleX(scale);content.setScaleY(scale)',s)
    def test_native_save_spring_keeps_system_controls(self):
        import shutil, subprocess
        native=ROOT/'scripts/widgets/android_v2/native'
        self.assertIn('new JournalSaveSurfaceV2(save,accent,high,dp(100),dp(16),dp(28))',self.editor)
        self.assertIn('save.jumpDrawablesToCurrentState()',self.editor)
        surface=(native/'JournalSaveSurfaceV2.java').read_text()
        for marker in ('ValueAnimator.areAnimatorsEnabled()', 'ANIMATOR_DURATION_SCALE',
                       'state_pressed','state_enabled','!host.isAttachedToWindow()',
                       'spring.retarget(','jumpToCurrentState()'):
            self.assertIn(marker,surface)
        self.assertNotIn('OnTouchListener',surface)
        # Compile and run the actual shared physics, not a Python copy of it.
        java=shutil.which('java'); javac=shutil.which('javac')
        if not java: self.skipTest('JDK required for native spring oracle')
        compiler=[javac] if javac else [java,'--module','jdk.compiler/com.sun.tools.javac.Main']
        with tempfile.TemporaryDirectory() as d:
            subprocess.run([*compiler,'-d',d,str(native/'JournalPressCurveV2.java'),
                            str(ROOT/'test/project/JournalWidgetPressProbe.java')],check=True)
            subprocess.run([java,'-cp',d,'eugggeneee.journal.JournalWidgetPressProbe'],check=True)

    def test_draft_write_and_cancel_are_separate(self):
        s=self.editor
        self.assertIn('setResult(RESULT_CANCELED)',s)
        self.assertIn('cancel.setOnClickListener(v->{if(!saving)finish();})',s)
        self.assertEqual(s.count('JournalWidgetV2Provider.saveConfiguration(getApplicationContext(),id,kind,chosen,System.currentTimeMillis())'),1)
        self.assertIn('if(ok){setResult(RESULT_OK,new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,id))',s)
        provider=(ROOT/'scripts/widgets/android_v2/native/JournalWidgetV2Provider.java').read_text()
        self.assertIn('if(store.edit().putString(key,selected).commit())saved=renderOne(c,id,k,at)',provider)
        self.assertIn('if(!saved){',provider)
        self.assertIn('undo.commit()',provider)
        self.assertIn('plan(c,at)',provider)
        self.assertIn('b.putString("draft",draft().toString())',s)

if __name__=='__main__':unittest.main()
