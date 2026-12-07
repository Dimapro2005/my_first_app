#!/usr/bin/env bash
set -euo pipefail

mkdir -p test
cat <<'EOF' > test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('ManicureApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureNotebookApp());
    await tester.pump();
    expect(find.text('Блокнот мастера'), findsOneWidget);
  });
}
EOF

if [ ! -f "android/app/build.gradle" ] && [ ! -f "android/app/build.gradle.kts" ]; then
  flutter create --platforms=android --project-name manicure_app .
fi

flutter pub get

# Включаем core library desugaring для flutter_local_notifications
if [ -f "android/app/build.gradle.kts" ]; then
  python3 - <<'PY'
from pathlib import Path

p = Path("android/app/build.gradle.kts")
s = p.read_text(encoding="utf-8")
if "isCoreLibraryDesugaringEnabled" not in s:
    s = s.replace(
        "compileOptions {",
        "compileOptions {\n        isCoreLibraryDesugaringEnabled = true",
        1,
    )
if "coreLibraryDesugaring(" not in s:
    s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
p.write_text(s, encoding="utf-8")
PY
elif [ -f "android/app/build.gradle" ]; then
  python3 - <<'PY'
from pathlib import Path

p = Path("android/app/build.gradle")
s = p.read_text(encoding="utf-8")
if "coreLibraryDesugaringEnabled" not in s:
    s = s.replace(
        "compileOptions {",
        "compileOptions {\n        coreLibraryDesugaringEnabled true",
        1,
    )
if "coreLibraryDesugaring " not in s:
    s += '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n}\n'
p.write_text(s, encoding="utf-8")
PY
fi

# Разрешения для уведомлений, будильников и экрана блокировки
python3 - <<'PY'
from pathlib import Path

m = Path("android/app/src/main/AndroidManifest.xml")
if m.exists():
    s = m.read_text(encoding="utf-8")
    perms = [
        "android.permission.POST_NOTIFICATIONS",
        "android.permission.SCHEDULE_EXACT_ALARM",
        "android.permission.USE_EXACT_ALARM",
        "android.permission.WAKE_LOCK",
        "android.permission.RECEIVE_BOOT_COMPLETED",
        "android.permission.USE_FULL_SCREEN_INTENT",
        "android.permission.VIBRATE",
        "android.permission.READ_CONTACTS",
    ]
    insert = "\n".join(f'    <uses-permission android:name="{x}" />' for x in perms if x not in s)
    if insert and "<application" in s:
        s = s.replace("<application", insert + "\n\n    <application", 1)
    m.write_text(s, encoding="utf-8")
PY

# MainActivity: реальный звук системного будильника + звонок по номеру
python3 - <<'PY'
from pathlib import Path

kt_files = list(Path("android/app/src/main").rglob("MainActivity.kt"))
for kt in kt_files:
    code = """package com.example.manicure_app

import android.content.Intent
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var activeRingtone: Ringtone? = null

    private fun playAlarmSound() {
        try {
            stopAlarmSound()
            var alarmUri: Uri? = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            if (alarmUri == null) {
                alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            }
            if (alarmUri == null) {
                alarmUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            }
            val r = RingtoneManager.getRingtone(applicationContext, alarmUri)
            if (r != null) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    r.audioAttributes = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    r.isLooping = false
                }
                r.play()
                activeRingtone = r
            }
        } catch (_: Exception) {
        }
    }

    private fun stopAlarmSound() {
        try {
            activeRingtone?.stop()
            activeRingtone = null
        } catch (_: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "manicure_app/dialer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openDialer" -> {
                        val rawPhone = call.argument<String>("phone")?.trim().orEmpty()
                        val encoded = Uri.encode(rawPhone)
                        val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$encoded"))
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        try {
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "playAlarm" -> {
                        playAlarmSound()
                        result.success(true)
                    }
                    "stopAlarm" -> {
                        stopAlarmSound()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        stopAlarmSound()
        super.onDestroy()
    }
}
"""
    kt.write_text(code, encoding="utf-8")
PY

flutter build apk --release
