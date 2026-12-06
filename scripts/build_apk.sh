#!/usr/bin/env bash
set -euo pipefail

mkdir -p test
cat <<'EOF' > test/widget_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:manicure_app/main.dart';

void main() {
  testWidgets('ManicureApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const ManicureApp());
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

# Добавляем разрешения для уведомлений и точных будильников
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
    ]
    insert = "\n".join(f'    <uses-permission android:name="{x}" />' for x in perms if x not in s)
    if insert and "<application" in s:
        s = s.replace("<application", insert + "\n\n    <application", 1)
    m.write_text(s, encoding="utf-8")
PY

# Пробрасываем manicure_app/dialer для открытия звонка
python3 - <<'PY'
from pathlib import Path

kt_files = list(Path("android/app/src/main").rglob("MainActivity.kt"))
for kt in kt_files:
    code = """package com.example.manicure_app

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "manicure_app/dialer")
            .setMethodCallHandler { call, result ->
                if (call.method == "openDialer") {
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
                } else {
                    result.notImplemented()
                }
            }
    }
}
"""
    kt.write_text(code, encoding="utf-8")
PY

flutter build apk --release
