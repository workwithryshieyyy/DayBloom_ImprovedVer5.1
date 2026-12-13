#!/usr/bin/env python3
"""Patch generated Android files for flutter_local_notifications."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1] / 'android'
manifest = root / 'app/src/main/AndroidManifest.xml'
if not manifest.exists():
    raise SystemExit(f'Missing generated manifest: {manifest}')
text = manifest.read_text(encoding='utf-8')
for permission in ('android.permission.POST_NOTIFICATIONS', 'android.permission.RECEIVE_BOOT_COMPLETED'):
    tag = f'<uses-permission android:name="{permission}" />'
    if tag not in text:
        text = text.replace('<manifest', '<manifest', 1)
        end = text.find('>', text.find('<manifest')) + 1
        text = text[:end] + '\n    ' + tag + text[end:]
receivers = '''
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
'''
if 'ScheduledNotificationReceiver' not in text:
    text = text.replace('</application>', receivers + '    </application>')
manifest.write_text(text, encoding='utf-8')

kts = root / 'app/build.gradle.kts'
groovy = root / 'app/build.gradle'
if kts.exists():
    text = kts.read_text(encoding='utf-8')
    if 'isCoreLibraryDesugaringEnabled' not in text:
        if 'compileOptions {' in text:
            text = re.sub(r'compileOptions\s*\{', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', text, count=1)
        else:
            text += '\nandroid {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n        sourceCompatibility = JavaVersion.VERSION_17\n        targetCompatibility = JavaVersion.VERSION_17\n    }\n}\n'
    if 'desugar_jdk_libs' not in text:
        text += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    kts.write_text(text, encoding='utf-8')
elif groovy.exists():
    text = groovy.read_text(encoding='utf-8')
    if 'coreLibraryDesugaringEnabled' not in text:
        if 'compileOptions {' in text:
            text = re.sub(r'compileOptions\s*\{', 'compileOptions {\n        coreLibraryDesugaringEnabled true', text, count=1)
        else:
            text += '\nandroid {\n    compileOptions {\n        coreLibraryDesugaringEnabled true\n        sourceCompatibility JavaVersion.VERSION_17\n        targetCompatibility JavaVersion.VERSION_17\n    }\n}\n'
    if 'desugar_jdk_libs' not in text:
        text += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    groovy.write_text(text, encoding='utf-8')
else:
    raise SystemExit('Neither app/build.gradle nor app/build.gradle.kts exists')
