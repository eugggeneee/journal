#!/usr/bin/env python3
"""Устанавливает готовые ресурсы Android и сохраняет имена алиасов при обновлении."""
import glob
import json
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ICONS = os.path.join(ROOT, 'assets', 'icons')
ANDROID = os.path.join(ROOT, 'android', 'app', 'src', 'main')


def warn(msg):
    print(f'::warning::{msg}')


def res_key(icon_id):
    """deepPurple → deep_purple (в именах ресурсов Android нет заглавных букв)."""
    return re.sub(r'([A-Z])', lambda m: '_' + m.group(1).lower(), icon_id)


def copy_resources(ids):
    res = os.path.join(ANDROID, 'res')
    source = os.path.join(ICONS, 'android')
    for icon_id in ids:
        name = 'ic_launcher' if icon_id == 'default' else 'ic_launcher_' + res_key(icon_id)
        for density in ('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi', 'anydpi-v26'):
            extension = '.xml' if density == 'anydpi-v26' else '.png'
            for suffix in ('', '_round'):
                path = os.path.join(source, 'mipmap-' + density, name + suffix + extension)
                if not os.path.isfile(path):
                    raise FileNotFoundError(path)
    shutil.copytree(source, res, dirs_exist_ok=True)


def enable_predictive_back(manifest):
    """Опт-ин Flutter в системный возврат, включая Android 13/14."""
    def patch(match):
        tag = match.group(0)
        flag = r'android:enableOnBackInvokedCallback="[^"]*"'
        expected = 'android:enableOnBackInvokedCallback="true"'
        if re.search(flag, tag):
            return re.sub(flag, expected, tag)
        return tag.replace('<application', f'<application {expected}', 1)

    return re.sub(r'<application\b[^>]*>', patch, manifest, count=1)


def patch_manifest(ids):
    path = os.path.join(ANDROID, 'AndroidManifest.xml')
    original = open(path, encoding='utf-8').read()
    s = enable_predictive_back(original)
    if 'activity-alias' in s:
        if s != original:
            open(path, 'w', encoding='utf-8').write(s)
        print('Манифест уже содержит алиасы — пропускаю')
        return True
    m = re.search(r'<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*>.*?</activity>', s, re.S)
    if not m:
        warn('Не найден MainActivity в AndroidManifest.xml — смена значка отключена')
        return False
    block = m.group(0)
    new_block = re.sub(r'\s*<category android:name="android.intent.category.LAUNCHER"\s*/>', '', block)
    if new_block == block:
        warn('В MainActivity нет категории LAUNCHER — смена значка отключена')
        return False
    s = s.replace(block, new_block)

    aliases = []
    for icon_id in ids:
        icon = '@mipmap/ic_launcher' if icon_id == 'default' else f'@mipmap/ic_launcher_{res_key(icon_id)}'
        enabled = 'true' if icon_id == 'default' else 'false'
        aliases.append(
            f'        <activity-alias android:name=".Icon_{icon_id}" android:targetActivity=".MainActivity"\n'
            f'            android:enabled="{enabled}" android:exported="true" android:icon="{icon}" android:roundIcon="{icon}_round">\n'
            '            <intent-filter>\n'
            '                <action android:name="android.intent.action.MAIN"/>\n'
            '                <category android:name="android.intent.category.LAUNCHER"/>\n'
            '            </intent-filter>\n'
            '        </activity-alias>\n')
    idx = s.rindex('</application>')
    s = s[:idx] + ''.join(aliases) + '    ' + s[idx:]
    open(path, 'w', encoding='utf-8').write(s)
    return True


KOTLIN = '''package %(pkg)s

import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val iconIds = listOf(%(ids)s)
    private var trackingChannel: MethodChannel? = null
    @Volatile private var foreground = false

    override fun onResume() {
        super.onResume()
        foreground = true
    }

    override fun onPause() {
        foreground = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        setIntent(intent)
        super.onNewIntent(intent)
        if (LessonTracking.isOpen(intent)) trackingChannel?.invokeMethod("routeAvailable", null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        trackingChannel?.setMethodCallHandler(null)
        trackingChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun trackOperation(result: MethodChannel.Result, operation: () -> Any?) {
        LessonTracking.QUEUE.execute {
            try {
                val value = operation()
                runOnUiThread { result.success(value) }
            } catch (e: Exception) {
                runOnUiThread { result.error("unavailable", "Отслеживание недоступно", null) }
            }
        }
    }

    private fun bindTracking(engine: FlutterEngine) {
        val app = applicationContext
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "eugggeneee.journal/tracking")
        trackingChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "deviceZone" -> result.success(java.util.TimeZone.getDefault().id)
                "settings" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + packageName)))
                        result.success(null)
                    } catch (e: android.content.ActivityNotFoundException) {
                        result.error("unavailable", "Настройки приложения недоступны", null)
                    }
                }
                "open" -> {
                    val pending = LessonTracking.isOpen(intent)
                    if (pending) intent.action = null
                    result.success(if (pending) "now" else null)
                }
                "syncTracking" -> trackOperation(result) { LessonTracking.sync(app, call.arguments as? Map<*, *>) }
                "refreshActiveTracking" -> trackOperation(result) { LessonTracking.refreshActive(app, call.arguments as? Map<*, *>) }
                "trackingStatus" -> trackOperation(result) { LessonTracking.status(app) }
                "trackNow" -> trackOperation(result) { foreground && LessonTracking.track(app, call.arguments as? Map<*, *>) }
                "stopTracking" -> trackOperation(result) { LessonTracking.stop(app) }
                else -> result.notImplemented()
            }
        }
    }


    private fun component(id: String) = ComponentName(packageName, "%(pkg)s.Icon_$id")

    private fun isOn(id: String): Boolean {
        val state = packageManager.getComponentEnabledSetting(component(id))
        return state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
            (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && id == "default")
    }

    private fun apply(id: String): Boolean = try {
        // сначала включаем новый значок, потом выключаем остальные — приложение не остаётся без значка
        packageManager.setComponentEnabledSetting(
            component(id), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
        for (other in iconIds) {
            if (other != id) {
                packageManager.setComponentEnabledSetting(
                    component(other), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
            }
        }
        true
    } catch (e: Exception) {
        false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bindTracking(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eugggeneee.journal/app_icon")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> result.success(iconIds.firstOrNull { isOn(it) } ?: "default")
                    "set" -> {
                        val id = call.argument<String>("id")
                        result.success(id != null && id in iconIds && apply(id))
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
'''


def patch_activity(ids):
    files = glob.glob(os.path.join(ANDROID, 'kotlin', '**', 'MainActivity.kt'), recursive=True) + \
            glob.glob(os.path.join(ANDROID, 'java', '**', 'MainActivity.kt'), recursive=True)
    if not files:
        warn('MainActivity.kt не найден — смена значка отключена')
        return False
    path = files[0]
    pkg = re.search(r'^package\s+([\w.]+)', open(path, encoding='utf-8').read(), re.M)
    if not pkg:
        warn('Не удалось определить пакет MainActivity — смена значка отключена')
        return False
    code = KOTLIN % {'pkg': pkg.group(1), 'ids': ', '.join(f'"{i}"' for i in ids)}
    open(path, 'w', encoding='utf-8').write(code)
    return True


def install_tracking():
    """Install the opt-in lesson notification, independently of launcher configuration."""
    native = os.path.join(ROOT, 'scripts', 'tracking', 'android')
    dest = os.path.join(ANDROID, 'java', 'eugggeneee', 'journal')
    os.makedirs(dest, exist_ok=True)
    for name in ('LessonWindow.java', 'LessonTracking.java', 'LessonTrackingEvents.java', 'LessonTrackingApplication.java'):
        shutil.copyfile(os.path.join(native, name), os.path.join(dest, name))
    path = os.path.join(ANDROID, 'AndroidManifest.xml')
    with open(path, encoding='utf-8') as stream:
        manifest = stream.read()
    app_type = 'android:name=".LessonTrackingApplication"'
    if app_type not in manifest:
        default = 'android:name="${applicationName}"'
        if default not in manifest:
            raise RuntimeError('Не найдена стандартная регистрация Android Application')
        manifest = manifest.replace(default, app_type, 1)
    flag = '<uses-permission android:name="android.permission.POST_PROMOTED_NOTIFICATIONS"/>'
    if 'android.permission.POST_PROMOTED_NOTIFICATIONS' not in manifest:
        manifest = manifest.replace('<application', flag + '\n    <application', 1)
    if 'android:name=".LessonTrackingEvents"' not in manifest:
        receiver = '''        <receiver android:name=".LessonTrackingEvents" android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
            </intent-filter>
        </receiver>
    '''
        manifest = manifest.replace('</application>', receiver + '</application>', 1)
    with open(path, 'w', encoding='utf-8') as stream:
        stream.write(manifest)


def main():
    if not os.path.isdir(ANDROID):
        warn('Папка android/ не найдена (сначала flutter create)')
        return 1
    # Do not silently package leftover sources from an earlier generated scaffold.
    # This command does not own possible developer edits inside that local copy.
    with open(os.path.join(ANDROID, 'AndroidManifest.xml'), encoding='utf-8') as stream:
        if 'android:name=".JournalApplication"' in stream.read():
            raise RuntimeError('Старая сборочная папка android/. Сохраните локальные изменения и '
                               'сгенерируйте платформу в чистой рабочей копии.')
    ids = json.load(open(os.path.join(ICONS, 'icons.json'), encoding='utf-8'))
    # Манифест правим только если получилось подготовить и код, и ресурсы — иначе значок пропадёт.
    copy_resources(ids)
    if patch_activity(ids) and patch_manifest(ids):
        print(f'Смена значка настроена: {len(ids)} значков')
    else:
        raise RuntimeError('Не удалось подключить смену значка')
    install_tracking()

    return 0


if __name__ == '__main__':
    sys.exit(main())
